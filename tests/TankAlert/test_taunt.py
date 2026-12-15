r"""TankAlert 도발 줄(4번째 줄) 판단을 Lua와 같은 순서로 흉내 낸다(TankAlert.lua 2026-12-15).
도발 성공·실패(CheckTaunt), 어그로 뺏김과 쓸 도발 권하기(CheckAggroLost, NextTaunt).
도발 실패는 실패만 알리고 다음 기술은 말하지 않는다(사용자 2026-12-15).
틱(0.25초)마다 Scan의 CheckTaunt → CheckAggroLost, 그 사이 이벤트(시전, 위협, 대상 바뀜, 전투 끝).
설계: docs/TankAlert/plans/2026-12-15-taunt-alerts-design.md
사용법: python -I tests/TankAlert/test_taunt.py"""
import pathlib
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
SCAN, TAUNT_CHECK_SECONDS, REPEAT_SECONDS, GCD_SECONDS = 0.25, 0.8, 3, 1.5

# 직업별 권하는 순서, 등급마다 ID (Lua TAUNTS와 같다)
TAUNTS = {
    "WARRIOR": [[355], [694, 7400, 7402, 20559, 20560], [1161]],
    "DRUID": [[6795], [5209]],
}
SPELL_NAMES = {355: "도발", 694: "조롱의 일격", 7400: "조롱의 일격", 7402: "조롱의 일격",
               20559: "조롱의 일격", 20560: "조롱의 일격", 1161: "도전의 외침",
               6795: "포효", 5209: "도전의 포효", 25780: "정의의 격노"}
L = {
    "TAUNT_HIT": "도발 성공", "TAUNT_FAILED": "도발 실패!", "AGGRO_LOST": "어그로 뺏김!",
    "TANK_TAG": "(탱커)", "NO_TAUNT_READY": "(도발 대기 중)",
}
SOUND = {"tauntHit": False, "tauntMiss": True, "aggroLost": True}


def taunt_names(cls):
    """Lua LoadTauntNames: 내 직업 도발의 모든 등급 이름."""
    return {SPELL_NAMES[sid] for ranks in TAUNTS.get(cls, []) for sid in ranks}


def secret(v):
    return v is SECRET


def is_true(v):
    return not secret(v) and bool(v)


class Addon:
    def __init__(self, cls="WARRIOR", known=None, mode="auto", tank=True, lost_alert=True):
        self.cls, self.mode, self.tank, self.lost_alert = cls, mode, tank, lost_alert
        self.known = set(known if known is not None else [355, 694, 7400, 1161, 6795, 5209])
        self.taunt_names = taunt_names(cls)
        self.cooldowns = {}      # spellID -> {"isActive":, "isOnGCD":, "duration":}
        self.threat = {"player": (True, True)}   # unit -> (readable, isTanking)
        self.group = []          # 파티·공격대원 토큰(나 빼고)
        self.names = {}
        self.roles = {}
        self.target_target = None
        self.in_combat = True
        self.target = "mob1"
        self.target_dead = False
        self.player_dead = False
        # Lua 지역 변수
        self.taunt_deadline = None
        self.taunt_at = None
        self.held = False
        self.repeat_until = {}
        self.reads = {}
        self.alerts = []         # (시각, 종류, 글, 소리, 기록, delay)

    # --- Lua와 같은 함수 ---
    def count_read(self, name, value):
        state = "secret" if secret(value) else "empty" if value is None else "plain"
        key = f"instance.{name}.{state}"
        self.reads[key] = self.reads.get(key, 0) + 1

    def read_target_threat(self, unit):
        readable, tanking = self.threat.get(unit, (True, None))
        if not readable:
            return False, None
        return True, tanking

    def can_alert(self, key, now, seconds):
        if now < self.repeat_until.get(key, 0):
            return False
        self.repeat_until[key] = now + seconds
        return True

    def show_alert(self, now, kind, text, delay=None):
        self.alerts.append((now, kind, text, SOUND[kind], True, delay))

    def present(self, now, kind, text, silent):
        self.alerts.append((now, kind, text, SOUND[kind] and not silent, False, None))

    def watching(self):
        return self.mode == "on" or (self.mode == "auto" and self.tank)

    def hostile_target(self):
        return self.target is not None and not self.target_dead

    def known_rank(self, ranks):
        for sid in reversed(ranks):
            if sid in self.known:
                return sid
        return None

    def is_on_cooldown(self, sid):
        # 게임은 재사용 대기가 없어도 표를 돌려준다(isActive 거짓).
        info = self.cooldowns.get(sid, {"isActive": False, "isOnGCD": None, "duration": 0})
        active, gcd, duration = info.get("isActive"), info.get("isOnGCD"), info.get("duration")
        self.count_read("tauntCooldown", active)
        self.count_read("tauntCooldownGCD", gcd)
        if active is None and not secret(duration):
            active = isinstance(duration, (int, float)) and duration > 0
        if not is_true(active) or secret(gcd):
            return False
        if gcd is False:
            return True
        return gcd is None and not secret(duration) and isinstance(duration, (int, float)) \
            and duration > GCD_SECONDS

    def next_taunt(self):
        for ranks in TAUNTS.get(self.cls, []):
            sid = self.known_rank(ranks)
            if sid and not self.is_on_cooldown(sid):
                return SPELL_NAMES[sid]
        return None

    def taunt_advice(self, text):
        if self.cls not in TAUNTS:
            return text
        name = self.next_taunt()
        if name:
            return text + " → " + name
        return text + " " + L["NO_TAUNT_READY"]

    def find_holder(self):
        for unit in self.group:
            readable, tanking = self.read_target_threat(unit)
            if readable and tanking:
                return unit
        if self.target_target is not None:
            return "targettarget"
        return None

    def holder_label(self, unit):
        name = self.target_target if unit == "targettarget" else self.names.get(unit, "파티원")
        if self.roles.get(unit) == "TANK":
            return name + " " + L["TANK_TAG"]
        return name

    def check_taunt(self, now):
        if self.taunt_deadline is None:
            return
        readable, tanking = self.read_target_threat("player")
        if readable and tanking:
            self.taunt_deadline = None
            self.show_alert(now, "tauntHit", L["TAUNT_HIT"], round((now - self.taunt_at) * 1000))
        elif now >= self.taunt_deadline - 1e-9:
            self.taunt_deadline = None
            self.held = False
            if readable and not self.target_dead:
                self.show_alert(now, "tauntMiss", L["TAUNT_FAILED"])

    def check_aggro_lost(self, now):
        if not (self.lost_alert and self.watching() and self.in_combat and self.hostile_target()
                and not self.player_dead):
            self.held = False
            return
        if self.taunt_deadline is not None:
            return
        readable, tanking = self.read_target_threat("player")
        if not readable:
            return
        if tanking:
            self.held = True
            return
        if not self.held:
            return
        holder = self.find_holder()
        if tanking is None and holder is None:
            return
        self.held = False
        text = L["AGGRO_LOST"]
        if holder:
            text += " " + self.holder_label(holder)
        text = self.taunt_advice(text)
        if self.can_alert("aggroLost", now, REPEAT_SECONDS):
            self.show_alert(now, "aggroLost", text)
        else:
            self.present(now, "aggroLost", text, True)

    def on_spell_succeeded(self, now, sid):
        self.count_read("castSpellID", sid)
        if self.mode == "off" or secret(sid):
            return
        if SPELL_NAMES.get(sid) not in self.taunt_names:
            return
        readable, tanking = self.read_target_threat("player")
        if readable and not tanking and self.target is not None:
            self.taunt_at = now
            self.taunt_deadline = now + TAUNT_CHECK_SECONDS

    def scan(self, now):
        if self.mode == "off":
            self.held = False
            return
        self.check_taunt(now)
        self.check_aggro_lost(now)

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        if kind == "cast":
            self.on_spell_succeeded(now, args[0])
        elif kind == "threat":
            self.threat[args[0]] = args[1]
        elif kind == "cd":
            self.cooldowns[args[0]] = args[1]
        elif kind == "target":
            self.target = args[0]
            self.target_dead = False
            self.taunt_deadline = None
            self.held = False
        elif kind == "regen":
            self.in_combat = False
            self.held = False
        elif kind == "combat":
            self.in_combat = True
        elif kind == "dead":
            self.target_dead = True
        elif kind == "playerDead":
            self.player_dead = True
        elif kind == "tt":
            self.target_target = args[0]


def run(events, until=8.0, setup=None, **opts):
    addon = Addon(**opts)
    if setup:
        setup(addon)
    events = sorted(events, key=lambda e: e[0])
    t, i = 0.0, 0
    while t <= until + 1e-9:
        while i < len(events) and events[i][0] <= t + 1e-9:
            addon.event(*events[i])
            i += 1
        addon.scan(round(t, 2))
        t += SCAN
    return addon


def party(addon, roles=None):
    """딜러(party1)와 탱커(party2). 둘 다 처음에는 탱킹하지 않는다."""
    addon.group = ["party1", "party2"]
    addon.names = {"party1": "딜러", "party2": "탱커"}
    addon.roles = roles or {"party1": "DAMAGER", "party2": "TANK"}
    addon.threat.update({"party1": (True, False), "party2": (True, False)})


NOT_TANKING = (True, False)
TANKING = (True, True)
LOST = [(2.0, "threat", "player", NOT_TANKING), (2.0, "threat", "party1", TANKING)]
cases = []


def case(name, addon, expected):
    got = [(a[0], a[1], a[2], a[3], a[4]) + ((a[5],) if a[5] is not None else ()) for a in addon.alerts]
    cases.append((name, got == expected, got, expected))


def cd(at, sid, active, gcd, duration):
    return (at, "cd", sid, {"isActive": active, "isOnGCD": gcd, "duration": duration})


def lost_with(events, **opts):
    """딜러가 2.0초에 가져가는 판에 events를 더해 돌린다."""
    return run(events + LOST, setup=party, **opts)


MISS = [(2.0, "tauntMiss", "도발 실패!", True, True)]

# 도발 성공·실패 -------------------------------------------------------------
start_free = [(0.0, "threat", "player", NOT_TANKING)]
case("A 도발 성공(250ms)", run(start_free + [(1.0, "cast", 355), (1.2, "threat", "player", TANKING)]),
     [(1.25, "tauntHit", "도발 성공", False, True, 250)])
# 실패는 실패만 알린다. 다른 도발이 준비됐든 대기 중이든 글이 같다.
case("B 도발 실패", run(start_free + [(1.0, "cast", 355)]), MISS)
case("C 다른 도발이 모두 대기 중이어도 실패만",
     run(start_free + [cd(1.0, 7400, True, False, 120), cd(1.0, 1161, True, False, 600), (1.0, "cast", 355)]),
     MISS)
case("D 조롱의 일격(높은 등급) 실패", run(start_free + [(1.0, "cast", 7400)]), MISS)
case("E 도전의 외침도 도발로 판단", run(start_free + [(1.0, "cast", 1161)]), MISS)
case("H 이미 탱킹 중일 때 쓴 도발은 판단 안 함", run([(1.0, "cast", 355)]), [])
case("I 판단 중 대상 바뀜", run(start_free + [(1.0, "cast", 355), (1.5, "target", "mob2")]), [])
case("J 대상이 죽으면 실패라 하지 않음", run(start_free + [(1.0, "cast", 355), (1.5, "dead")]), [])
case("K 위협 숨김이면 실패라 하지 않음",
     run(start_free + [(1.0, "cast", 355), (1.1, "threat", "player", (False, None))]), [])
case("L 드루이드 포효 실패", run(start_free + [(1.0, "cast", 6795)], cls="DRUID"), MISS)
case("M 도발 아닌 기술", run(start_free + [(1.0, "cast", 25780)]), [])
case("M2 다른 직업의 도발은 내 도발이 아님", run(start_free + [(1.0, "cast", 355)], cls="DRUID"), [])

# 어그로 뺏김 ---------------------------------------------------------------
case("N 딜러가 가져감", run(LOST, setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True)])
case("O 다른 탱커가 가져감",
     run([(2.0, "threat", "player", NOT_TANKING), (2.0, "threat", "party2", TANKING)], setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! 탱커 (탱커) → 도발", True, True)])
case("P 가져간 사람 모름", run([(2.0, "threat", "player", NOT_TANKING)], setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! → 도발", True, True)])
case("Q 대상의 대상으로 찾음",
     run([(2.0, "threat", "player", NOT_TANKING), (2.0, "tt", "Cato")], setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! Cato → 도발", True, True)])
case("R1 위협 표에서 빠지고 가져간 사람 없음 → 조용",
     run([(2.0, "threat", "player", (True, None))], setup=party), [])
case("R2 위협 표에서 빠지고 딜러가 가져감",
     run([(2.0, "threat", "player", (True, None)), (2.0, "threat", "party1", TANKING)], setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True)])
case("S 처음부터 탱킹 안 함 → 조용", run([(0.0, "threat", "player", NOT_TANKING)], setup=party), [])
case("T 대상을 바꿨더니 그 몹은 남의 것 → 조용",
     run([(2.0, "target", "mob2"), (2.0, "threat", "player", NOT_TANKING)], setup=party), [])
case("U1 대상 죽음 → 조용", run([(1.9, "dead")] + LOST, setup=party), [])
case("U2 전투 끝 → 조용", run([(1.9, "regen")] + LOST, setup=party), [])
case("U3 내가 죽음 → 조용", run([(1.9, "playerDead")] + LOST, setup=party), [])
case("U4 경보 끔", run(LOST, setup=party, lost_alert=False), [])
case("U5 모드 끔", run(LOST, setup=party, mode="off"), [])
case("U6 자동인데 탱커 아님", run(LOST, setup=party, tank=False), [])
case("U7 위협 숨김 → 조용", run([(2.0, "threat", "player", (False, None))], setup=party), [])
case("V 3초 안 두 번째는 글자만",
     run(LOST + [(2.5, "threat", "player", TANKING), (3.0, "threat", "player", NOT_TANKING),
                 (4.0, "threat", "player", TANKING), (6.0, "threat", "player", NOT_TANKING)], setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True),
      (3.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", False, False),
      (6.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True)])

# 어그로 뺏김 때 권하는 도발(재사용 대기 판단) ---------------------------------
def lost_text(taunt):
    return [(2.0, "aggroLost", "어그로 뺏김! 딜러 " + taunt, True, True)]


case("W1 도발 대기 중이면 조롱의 일격", lost_with([cd(1.0, 355, True, False, 10)]), lost_text("→ 조롱의 일격"))
case("W2 GCD만 걸린 도발은 준비됨", lost_with([cd(1.0, 355, True, True, 1.5)]), lost_text("→ 도발"))
case("W3 isOnGCD 없음 + 1.5초는 준비됨", lost_with([cd(1.0, 355, True, None, 1.5)]), lost_text("→ 도발"))
case("W4 isOnGCD 없음 + 10초면 대기", lost_with([cd(1.0, 355, True, None, 10)]), lost_text("→ 조롱의 일격"))
case("W5 isOnGCD 숨김은 준비됨", lost_with([cd(1.0, 355, True, SECRET, SECRET)]), lost_text("→ 도발"))
case("W6 isActive 없음 + 10초면 대기", lost_with([cd(1.0, 355, None, None, 10)]), lost_text("→ 조롱의 일격"))
case("W7 조롱의 일격을 안 배움 → 도전의 외침",
     lost_with([cd(1.0, 355, True, False, 10)], known=[355, 1161]), lost_text("→ 도전의 외침"))
case("X 모든 도발 대기 중", lost_with([cd(1.0, sid, True, False, 600) for sid in (355, 7400, 1161)]),
     lost_text("(도발 대기 중)"))
case("Y 도발 없는 직업(성기사)", run(LOST, setup=party, cls="PALADIN"),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러", True, True)])
case("Y2 드루이드", run(LOST, setup=party, cls="DRUID"),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러 → 포효", True, True)])

# 뺏긴 순간 이미 도발을 눌렀으면 결과만 알린다(뺏김과 실패를 두 번 울리지 않는다).
case("Z1 뺏기자마자 도발 → 성공만",
     run(LOST + [(2.0, "cast", 355), (2.3, "threat", "player", TANKING)], setup=party),
     [(2.5, "tauntHit", "도발 성공", False, True, 500)])
case("Z2 뺏기자마자 도발 → 실패만",
     run(LOST + [(2.0, "cast", 355)], setup=party),
     [(3.0, "tauntMiss", "도발 실패!", True, True)])
case("Z3 뺏긴 뒤 알림, 도발 성공, 또 뺏김(3초 뒤)",
     run(LOST + [(2.4, "cast", 355), (2.6, "threat", "player", TANKING), (5.5, "threat", "player", NOT_TANKING)],
         setup=party),
     [(2.0, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True),
      (2.75, "tauntHit", "도발 성공", False, True, 350),
      (5.5, "aggroLost", "어그로 뺏김! 딜러 → 도발", True, True)])

# 재사용 대기 읽기를 센다(설계: 확인용 기록). 도발(대기 중)과 조롱의 일격(준비됨)을 한 번씩 읽는다.
reads = lost_with([cd(1.0, 355, True, None, 10)]).reads
reads_ok = reads.get("instance.tauntCooldown.plain") == 2 and reads.get("instance.tauntCooldownGCD.empty") == 2
# 도발 실패는 재사용 대기를 읽지 않는다.
miss_reads = run(start_free + [(1.0, "cast", 355)]).reads
reads_ok = reads_ok and not any("tauntCooldown" in key for key in miss_reads)

# 소리: 포에버에서 UI_RAID_BOSS_WHISPER_WARNING은 음량 1%라 들리지 않고, DBM은 보스 전투 동안 그 소리와
# RAID_BOSS_EMOTE_WARNING을 끈다(docs/forever-api.md). 두 경보는 공격대 경보 소리를 쓴다(사용자 2026-12-15).
LUA = (pathlib.Path(__file__).resolve().parents[2] / "addons" / "TankAlert" / "TankAlert.lua").read_text("utf-8")
for kind in ("tauntMiss", "aggroLost"):
    match = re.search(r"^\s*" + kind + r" = \{[^}]*sound = SOUNDKIT\.(\w+)", LUA, re.M)
    sound = match.group(1) if match else None
    cases.append((f"소리 {kind} = RAID_WARNING", sound == "RAID_WARNING", sound, "RAID_WARNING"))
for muted in ("UI_RAID_BOSS_WHISPER_WARNING", "RAID_BOSS_EMOTE_WARNING"):
    used = f"SOUNDKIT.{muted}" in LUA
    cases.append((f"들리지 않는 소리 {muted} 안 씀", not used, used, False))

out = []
for name, ok, got, expected in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f"\n      기대 {expected}"))
fails = sum(1 for c in cases if not c[1])
out.append(f"재사용 대기 읽기 셈: {'맞음' if reads_ok else '틀림'} {reads}")
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 읽기 셈 {'맞음' if reads_ok else '틀림'}")
print("\n".join(out))
sys.exit(0 if fails == 0 and reads_ok else 1)
