r"""TankAlert 방어 물약 경보(CheckPotion)를 Lua와 같은 순서로 흉내 낸다(TankAlert.lua 2026-12-16).
레이드에서 전투 중 보스를 내가 탱킹하는데 상급 돌방패(17540)·마법 저항(11364) 버프가 하나도 없고, 물약을 마실 수
있으면 1번째 줄에 보라 "방어 물약 먹어!"를 띄워 두고 준비 확인 소리를 낸다(나타날 때와 그 뒤 20초마다).
버프는 전투 중 숨김이라, 읽을 수 있을 때 끝나는 시각을 적고 전투 중에는 내 시전 성공으로 마신 것을 안다.
설계: docs/TankAlert/plans/2026-12-16-defense-potion-design.md
사용법: python -I tests/TankAlert/test_potion.py"""
import pathlib
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
SCAN = 0.25
POTION_COOLDOWN_SECONDS, POTION_REPEAT_SECONDS = 120, 20
TEXT = "방어 물약 먹어!"
STONESHIELD, MAGIC_RES = 17540, 11364
ITEMS = {STONESHIELD: 13455, MAGIC_RES: 9036}


def secret(v):
    return v is SECRET


def plain_number(v):
    return not secret(v) and isinstance(v, (int, float))


class Game:
    """게임 쪽 실제 상태. 애드온은 읽을 수 있는 만큼만 본다."""
    def __init__(self):
        self.auras_secret = False         # 전투 중에는 True
        self.auras = {}                   # spell -> (expires, duration)
        self.real_duration = {STONESHIELD: 120, MAGIC_RES: 180}
        self.cd_secret = False
        self.cooldown = (0, 0, 1)         # start, duration, enable
        self.counts = {13455: 3, 9036: 2}


class Addon:
    def __init__(self, mode="auto", tank=True, alert=True, raid=True):
        self.mode, self.tank, self.alert, self.raid = mode, tank, alert, raid
        self.combat = False
        self.dead = False
        self.tanking_boss = True
        self.game = Game()
        # Lua의 POTIONS: 물약마다 끝나는 시각과 지속 시간(읽으면 고친다)
        self.potions = {STONESHIELD: {"expires": None, "duration": 120},
                        MAGIC_RES: {"expires": None, "duration": 180}}
        self.drank_at = None
        self.shown = False
        self.sound_at = None
        self.line = None      # 1번째 줄의 (종류, 글) 또는 None
        self.sounds = []      # (시각, 종류)
        self.logs = []
        self.reads = {}
        self.timeline = {}

    def count_read(self, name, value):
        state = "secret" if secret(value) else "empty" if value is None else "plain"
        key = f"instance.{name}.{state}"
        self.reads[key] = self.reads.get(key, 0) + 1

    def watching(self):
        return self.mode == "on" or (self.mode == "auto" and self.tank)

    # --- Lua와 같은 함수 ---
    def read_potion_buff(self, spell, now):
        potion = self.potions[spell]
        g = self.game
        if not g.auras_secret:
            aura = g.auras.get(spell)
            if aura and aura[0] <= now:
                aura = None
            if aura:
                expires, duration = aura
                if plain_number(expires):
                    potion["expires"] = expires
                if plain_number(duration) and duration > 0:
                    potion["duration"] = duration
                return True
            potion["expires"] = None
            return False
        return potion["expires"] is not None and now < potion["expires"]

    def potion_ready(self, now):
        g = self.game
        for spell in (STONESHIELD, MAGIC_RES):
            cd = SECRET if g.cd_secret else g.cooldown
            start, duration, enable = (SECRET, SECRET, SECRET) if secret(cd) else cd
            self.count_read("potionCooldown", duration)
            if plain_number(start) and plain_number(duration):
                if enable == 0 or enable is False:
                    return False
                return not (duration > 0 and start + duration > now)
        return self.drank_at is None or now >= self.drank_at + POTION_COOLDOWN_SECONDS

    def has_potions(self):
        for item in (13455, 9036):
            count = self.game.counts.get(item, 0)
            if secret(count) or not isinstance(count, int) or count > 0:
                return True
        return False

    def set_warning(self, show, now):
        if show and not self.shown:
            self.shown, self.sound_at = True, now
            self.line = ("potion", TEXT)
            self.sounds.append((now, "potion"))
            self.logs.append(now)
        elif show and now - self.sound_at >= POTION_REPEAT_SECONDS - 1e-9:
            self.sound_at = now
            self.sounds.append((now, "potion"))
        elif not show and self.shown:
            self.shown = False
            if self.line and self.line[0] == "potion":
                self.line = None

    def check_potion(self, now):
        active = False
        for spell in (STONESHIELD, MAGIC_RES):
            if self.read_potion_buff(spell, now):
                active = True
        show = (self.alert and self.watching() and self.raid and self.combat and not self.dead
                and self.tanking_boss)
        if show:
            show = not active and self.potion_ready(now) and self.has_potions()
        self.set_warning(bool(show), now)

    def on_spell(self, now, spell):
        potion = self.potions.get(spell)
        if potion:
            potion["expires"] = now + potion["duration"]
            self.drank_at = now

    def scan(self, now):
        if self.mode == "off":
            self.set_warning(False, now)
        else:
            self.check_potion(now)
        self.timeline[round(now, 2)] = self.line

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        g = self.game
        if kind == "pull":
            self.combat, g.auras_secret = True, True
        elif kind == "regen":
            self.combat, g.auras_secret = False, False
        elif kind == "drink":
            spell = args[0]
            g.auras[spell] = (now + g.real_duration[spell], g.real_duration[spell])
            g.cooldown = (now, POTION_COOLDOWN_SECONDS, 1)
            self.on_spell(now, spell)
        elif kind == "buff":          # 전투 전에 이미 걸려 있던 버프(끝나는 시각, 지속)
            g.auras[args[0]] = (args[1], args[2])
        elif kind == "cd":
            g.cooldown = args[0]
        elif kind == "cdSecret":
            g.cd_secret = True
        elif kind == "counts":
            g.counts = args[0]
        elif kind == "duration":      # 포에버의 실제 지속 시간이 다를 때
            g.real_duration[args[0]] = args[1]
        elif kind == "boss":
            self.tanking_boss = args[0]
        elif kind == "dead":
            self.dead = True
        elif kind == "off":
            self.alert = False
        elif kind == "other":         # 1번째 줄의 다른 글(태세 경고 등)
            self.line = args[0]


def run(events, until=10.0, **opts):
    addon = Addon(**opts)
    events = sorted(events, key=lambda e: e[0])
    t, i = 0.0, 0
    while t <= until + 1e-9:
        while i < len(events) and events[i][0] <= t + 1e-9:
            addon.event(*events[i])
            i += 1
        addon.scan(round(t, 2))
        t += SCAN
    return addon


cases = []


def case(name, addon, sounds, at=None):
    ok = addon.sounds == sounds
    got_at = {}
    for t, want in (at or {}).items():
        got_at[t] = addon.timeline.get(t)
        ok = ok and got_at[t] == want
    cases.append((name, ok, (addon.sounds, got_at), (sounds, at)))


SHOWN = ("potion", TEXT)
PULL = (1.0, "pull")

case("A 보스 탱킹, 버프 없음, 물약 준비 → 보라 글자 띄워 둠과 소리", run([PULL]),
     [(1.0, "potion")], {0.75: None, 1.0: SHOWN, 10.0: SHOWN})
case("B 계속 없으면 20초마다 소리, 기록은 처음 한 번", run([PULL], until=45),
     [(1.0, "potion"), (21.0, "potion"), (41.0, "potion")])
case("C 전투 중에 돌방패를 마시면 지움, 120초 뒤 다시(재사용 대기도 끝)",
     run([PULL, (3.0, "drink", STONESHIELD)], until=125),
     [(1.0, "potion"), (123.0, "potion")], {3.0: None, 122.75: None, 123.0: SHOWN})
case("D 마법 저항은 180초 가지만 재사용 대기 120초가 지나도 버프가 있으면 조용",
     run([PULL, (3.0, "drink", MAGIC_RES)], until=185),
     [(1.0, "potion"), (183.0, "potion")], {130.0: None, 183.0: SHOWN})
case("E 전투 전에 마신 버프(읽힘)는 전투 중에도 끝나는 시각까지 있음",
     run([(0.0, "buff", STONESHIELD, 100.0, 120), (0.5, "cd", (-20.0, 120, 1)), PULL], until=101),
     [(100.0, "potion")], {50.0: None, 100.0: SHOWN})
case("F 물약 재사용 대기 중이면 조용(읽힘), 끝나면 알림",
     run([(0.0, "cd", (-110.0, 120, 1)), PULL], until=12), [(10.0, "potion")], {9.75: None, 10.0: SHOWN})
case("G 재사용 대기가 전투 끝까지 미뤄짐(enable 0)이면 조용", run([(0.0, "cd", (5.0, 120, 0)), PULL]), [])
case("H 재사용 대기가 숨김이면 마지막으로 마신 때부터 2분",
     run([(0.0, "cdSecret"), PULL, (2.0, "drink", STONESHIELD), (2.0, "duration", STONESHIELD, 60)], until=125),
     [(1.0, "potion"), (122.0, "potion")], {62.0: None, 121.75: None, 122.0: SHOWN})
case("I 가방에 물약이 없으면 조용", run([(0.0, "counts", {13455: 0, 9036: 0}), PULL]), [])
case("J 한쪽 물약만 있어도 알림", run([(0.0, "counts", {13455: 0, 9036: 1}), PULL]), [(1.0, "potion")])
case("K 개수가 숨김이면 있는 것으로 봄", run([(0.0, "counts", {13455: SECRET, 9036: 0}), PULL]), [(1.0, "potion")])
case("L 읽은 지속 시간을 기억: 전투 전 버프가 150초였으면 전투 중 마신 것도 150초",
     run([(0.0, "buff", STONESHIELD, 0.5, 150), PULL, (2.0, "drink", STONESHIELD), (2.0, "cd", (2.0, 120, 1))],
         until=153),
     [(1.0, "potion"), (152.0, "potion")], {151.75: None, 152.0: SHOWN})
case("M 보스를 탱킹하지 않으면(교대) 지우고, 다시 잡으면 알림",
     run([PULL, (3.0, "boss", False), (5.0, "boss", True)]),
     [(1.0, "potion"), (5.0, "potion")], {3.0: None, 5.0: SHOWN})
case("N1 레이드가 아니면 조용", run([PULL], raid=False), [])
case("N2 전투 밖이면 조용", run([]), [])
case("N3 전투가 끝나면 지움", run([PULL, (4.0, "regen")]), [(1.0, "potion")], {4.0: None})
case("N4 내가 죽으면 지움", run([PULL, (4.0, "dead")]), [(1.0, "potion")], {4.0: None})
case("N5 경보를 끄면 지움", run([PULL, (4.0, "off")]), [(1.0, "potion")], {4.0: None})
case("N6 모드 끔", run([PULL], mode="off"), [])
case("N7 자동인데 탱커 아님", run([PULL], tank=False), [])
case("O 1번째 줄의 다른 글은 지우지 않음",
     run([PULL, (3.0, "other", ("tankState", "방어 태세 아님!")), (4.0, "regen")]),
     [(1.0, "potion")], {4.0: ("tankState", "방어 태세 아님!")})

# 물약 재사용 대기 읽기를 센다(틱마다 첫 물약에서 읽히면 1번, 숨김이면 두 물약 2번).
r1 = run([PULL], until=1.5).reads
r2 = run([(0.0, "cdSecret"), PULL], until=1.5).reads
reads_ok = r1 == {"instance.potionCooldown.plain": 3} and r2 == {"instance.potionCooldown.secret": 6}

# Lua가 설계와 같은 줄·색·소리·문구·물약 번호를 쓰는지 본다.
LUA = (pathlib.Path(__file__).resolve().parents[2] / "addons" / "TankAlert" / "TankAlert.lua").read_text("utf-8")
alert = re.search(r"^\s*potion = \{([^}]*)\}", LUA, re.M)
body = alert.group(1) if alert else ""
state = re.search(r"^local function SetTankStateWarning\(text\)\n(.*?)^end$", LUA, re.M | re.S)
lua_checks = {
    "줄 1": "line = 1" in body,
    "보라": "r = 0.7, g = 0.45, b = 1" in body,
    "준비 확인 소리": "sound = SOUNDKIT.READY_CHECK" in body,
    "문구 KO": 'DRINK_POTION = "방어 물약 먹어!"' in LUA,
    "문구 EN": 'DRINK_POTION = "Drink a defense potion!"' in LUA,
    "물약 번호": "{ item = 13455, spell = 17540, duration = 120 }" in LUA
    and "{ item = 9036, spell = 11364, duration = 180 }" in LUA,
    "재사용 대기 2분, 소리 20초": "POTION_COOLDOWN_SECONDS = 120" in LUA and "POTION_REPEAT_SECONDS = 20" in LUA,
    "레이드만": '"raid"' in (re.search(r"^local function CheckPotion\(now\)\n(.*?)^end$", LUA, re.M | re.S)
                           or re.match("", "")).group(0),
    "보스 분류": '"worldboss"' in LUA,
    "켜고 끄기": 'command == "potion"' in LUA and "TankAlertDB.potionAlert == nil" in LUA,
    "태세 경고는 자기 글만 지움": bool(state) and 'kind == "tankState"' in state.group(1),
}
for name, ok in lua_checks.items():
    cases.append((f"Lua {name}", ok, ok, True))

out = []
for name, ok, got, expected in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f"\n      기대 {expected}"))
fails = sum(1 for c in cases if not c[1])
out.append(f"재사용 대기 읽기 셈: {'맞음' if reads_ok else '틀림'} {r1} {r2}")
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 읽기 셈 {'맞음' if reads_ok else '틀림'}")
print("\n".join(out))
sys.exit(0 if fails == 0 and reads_ok else 1)
