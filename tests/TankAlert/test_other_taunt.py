r"""TankAlert 다른 탱커 도발 실패 경보(OnGroupSpellSucceeded, CheckOtherTaunts)를 Lua와 같은 순서로 흉내 낸다
(TankAlert.lua 2026-12-16). 다른 파티·공격대원이 도발을 쓰고 0.8초 안에 그 대상을 잡지 못하면 4번째 줄에
분홍 "이름 (탱커) 도발 실패!"와 공격대 경보 소리(한 사람당 3초에 한 번).
설계: docs/TankAlert/plans/2026-12-16-other-tank-alerts-design.md
사용법: python -I tests/TankAlert/test_other_taunt.py"""
import pathlib
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
SCAN, MESSAGE_SECONDS = 0.25, 2.5
TAUNT_CHECK_SECONDS, REPEAT_SECONDS = 0.8, 3
TEXT = "%s 도발 실패!"
TANK_TAG = "(탱커)"
# 모든 직업의 도발(모든 등급) — 이름으로 비교하므로 여기서는 번호를 이름으로 바꾼다.
SPELL_NAMES = {355: "도발", 694: "조롱의 일격", 20560: "조롱의 일격", 1161: "도전의 외침",
               6795: "포효", 5209: "도전의 포효", 78: "영웅의 일격"}
TAUNT_NAMES = {"도발", "조롱의 일격", "도전의 외침", "포효", "도전의 포효"}


def secret(v):
    return v is SECRET


class Line:
    def __init__(self):
        self.shown, self.kind, self.text, self.hide_at = False, None, None, None


class Unit:
    def __init__(self, role, name, target="mob1", hostile=True, tanking=False):
        self.role, self.name = role, name
        self.target, self.hostile, self.tanking = target, hostile, tanking
        self.dead = False
        self.me = False


class Addon:
    def __init__(self, mode="auto", tank=True, alert=True, raid=False):
        self.mode, self.tank, self.alert, self.raid = mode, tank, alert, raid
        self.units = {"party1": Unit("TANK", "탱커"), "party2": Unit("DAMAGER", "딜러"),
                      "raid5": Unit("TANK", "방패"), "raid2": Unit("TANK", "나")}
        self.units["raid2"].me = True
        # 공격대에서 raid5는 같은 조라 party2 토큰으로도 온다.
        self.pending = {}
        self.line = Line()
        self.repeat_until = {}
        self.reads = {}
        self.alerts = []      # (시각, 종류, 글) — 소리·기록이 난 경보
        self.timeline = {}

    # --- Lua와 같은 함수 ---
    def count_read(self, name, value):
        state = "secret" if secret(value) else "empty" if value is None else "plain"
        key = f"instance.{name}.{state}"
        self.reads[key] = self.reads.get(key, 0) + 1

    def can_alert(self, key, now, seconds):
        if now < self.repeat_until.get(key, 0):
            return False
        self.repeat_until[key] = now + seconds
        return True

    def present(self, now, kind, text):
        line = self.line
        line.shown, line.kind, line.text, line.hide_at = True, kind, text, now + MESSAGE_SECONDS

    def watching(self):
        return self.mode == "on" or (self.mode == "auto" and self.tank)

    def label(self, unit):
        u = self.units[unit]
        return u.name + (" " + TANK_TAG if u.role == "TANK" else "")

    def on_group_cast(self, now, unit, spell):
        pattern = r"raid\d+" if self.raid else r"party\d+"
        if not re.fullmatch(pattern, unit):
            return
        if self.mode == "off" or not self.alert or unit not in self.units or self.units[unit].me:
            return
        self.count_read("groupCastSpellID", spell)
        if secret(spell):
            return
        if SPELL_NAMES.get(spell) not in TAUNT_NAMES:
            return
        u = self.units[unit]
        if u.target is None or not u.hostile:
            return
        if secret(u.tanking) or u.tanking:
            return
        guid = None if secret(u.target) else u.target
        self.pending[unit] = (now + TAUNT_CHECK_SECONDS, guid)

    def check_other_taunts(self, now):
        for unit in list(self.pending):
            deadline, guid = self.pending[unit]
            u = self.units[unit]
            active = self.alert and self.watching() and u.target is not None
            if active and guid is not None and not secret(u.target) and u.target != guid:
                active = False
            if not active or secret(u.tanking) or u.tanking:
                del self.pending[unit]
            elif now >= deadline - 1e-9:
                del self.pending[unit]
                if not u.dead:
                    text = TEXT % self.label(unit)
                    self.present(now, "otherTauntMiss", text)
                    if self.can_alert(unit + "otherTaunt", now, REPEAT_SECONDS):
                        self.alerts.append((now, "otherTauntMiss", text))

    def scan(self, now):
        if self.line.hide_at is not None and now >= self.line.hide_at - 1e-9:
            self.line.shown, self.line.hide_at = False, None
        if self.mode == "off":
            self.pending.clear()
        else:
            self.check_other_taunts(now)
        self.timeline[round(now, 2)] = (self.line.shown, self.line.kind, self.line.text) if self.line.shown \
            else (False,)

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        if kind == "cast":
            self.on_group_cast(now, *args)
        elif kind == "tank":
            self.units[args[0]].tanking = args[1]
        elif kind == "target":
            self.units[args[0]].target = args[1]
        elif kind == "dead":
            self.units[args[0]].dead = True
        elif kind == "off":
            self.alert = False
        elif kind == "roster":
            self.pending.clear()


def run(events, until=4.0, **opts):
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


def case(name, addon, alerts, at=None):
    ok = addon.alerts == alerts
    got_at = {}
    for t, want in (at or {}).items():
        got_at[t] = addon.timeline.get(t)
        ok = ok and got_at[t] == want
    cases.append((name, ok, (addon.alerts, got_at), (alerts, at)))


def shown(text):
    return (True, "otherTauntMiss", text)


HIDDEN = (False,)
CAST = (1.0, "cast", "party1", 355)
MISS = [(2.0, "otherTauntMiss", "탱커 (탱커) 도발 실패!")]

case("A 탱커 도발 뒤 0.8초 안에 못 잡으면 분홍 글자와 소리", run([CAST]), MISS,
     {1.75: HIDDEN, 2.0: shown("탱커 (탱커) 도발 실패!"), 4.0: shown("탱커 (탱커) 도발 실패!")})
case("B 0.8초 안에 잡으면 조용", run([CAST, (1.5, "tank", "party1", True)]), [], {2.0: HIDDEN})
case("C 이미 탱킹 중일 때 쓴 도발은 판단 안 함",
     run([(0.0, "tank", "party1", True), CAST, (1.25, "tank", "party1", False)]), [])
case("D 역할이 탱커가 아니면 (탱커) 없이", run([(1.0, "cast", "party2", 355)]),
     [(2.0, "otherTauntMiss", "딜러 도발 실패!")])
case("E 도발이 아닌 기술은 안 봄", run([(1.0, "cast", "party1", 78)]), [])
case("F 기술 번호가 숨김이면 안 봄", run([(1.0, "cast", "party1", SECRET)]), [])
case("G 판단 전에 대상이 죽으면 조용", run([CAST, (1.5, "dead", "party1")]), [])
case("H1 판단 전에 대상을 바꾸면 조용", run([CAST, (1.5, "target", "party1", "mob2")]), [])
case("H2 대상 GUID가 숨김이면 지금 대상으로 판단",
     run([(0.0, "target", "party1", SECRET), CAST]), MISS)
case("I1 공격대에서는 raid 토큰만(같은 시전이 party로도 옴)",
     run([(1.0, "cast", "party2", 355), (1.0, "cast", "raid5", 355)], raid=True),
     [(2.0, "otherTauntMiss", "방패 (탱커) 도발 실패!")])
case("I2 파티에서는 party 토큰만", run([(1.0, "cast", "raid5", 355)]), [])
case("I3 공격대에서 내 raid 토큰은 안 봄", run([(1.0, "cast", "raid2", 355)], raid=True), [])
case("J 판단 때 탱킹 값이 숨김이면 조용", run([CAST, (1.5, "tank", "party1", SECRET)]), [])
case("K 시전 때 탱킹 값이 숨김이면 안 봄", run([(0.0, "tank", "party1", SECRET), CAST]), [])
case("L 대상이 적이 아니면 안 봄", run([(0.0, "target", "party1", None), CAST]), [])
case("M 위협 표에 없던(nil) 대상도 판단", run([(0.0, "tank", "party1", None), CAST]), MISS)
case("N1 경보 끔", run([CAST], alert=False), [])
case("N2 모드 끔", run([CAST], mode="off"), [])
case("N3 자동인데 내가 탱커 아님", run([CAST], tank=False), [])
case("N4 판단 중에 경보를 끄면 조용", run([CAST, (1.5, "off")]), [])
case("O 3초 안에 같은 사람이 또 실패하면 글자만",
     run([CAST, (2.5, "cast", "party1", 694)], until=5), MISS,
     {3.5: shown("탱커 (탱커) 도발 실패!")})
case("P 3초 지나 또 실패하면 소리", run([CAST, (4.5, "cast", "party1", 6795)], until=6),
     MISS + [(5.5, "otherTauntMiss", "탱커 (탱커) 도발 실패!")])
for spell, spell_name in ((20560, "조롱의 일격 높은 등급"), (1161, "도전의 외침"), (5209, "도전의 포효")):
    case(f"Q {spell_name}도 도발", run([(1.0, "cast", "party1", spell)]), MISS)
case("R 명단이 바뀌면(토큰이 바뀜) 판단을 버림", run([CAST, (1.5, "roster")]), [])

# 다른 사람의 기술 번호가 읽히는지 센다.
reads = run([CAST, (1.0, "cast", "party2", SECRET)]).reads
reads_ok = reads == {"instance.groupCastSpellID.plain": 1, "instance.groupCastSpellID.secret": 1}

# Lua가 설계와 같은 색·소리·문구·이벤트를 쓰는지 본다.
LUA = (pathlib.Path(__file__).resolve().parents[2] / "addons" / "TankAlert" / "TankAlert.lua").read_text("utf-8")
alert = re.search(r"^\s*otherTauntMiss = \{([^}]*)\}", LUA, re.M)
body = alert.group(1) if alert else ""
lua_checks = {
    "줄 4": "line = 4" in body,
    "분홍": "r = 1, g = 0.4, b = 0.8" in body,
    "공격대 경보 소리": "sound = SOUNDKIT.RAID_WARNING" in body,
    "문구 KO": 'OTHER_TAUNT_FAILED = "%s 도발 실패!"' in LUA,
    "문구 EN": 'OTHER_TAUNT_FAILED = "%s taunt failed!"' in LUA,
    "모든 유닛 시전 받기": 'events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")' in LUA
    and 'RegisterUnitEvent("UNIT_SPELLCAST_SUCCEEDED"' not in LUA,
    "토큰 갈래": '"^raid%d+$"' in LUA and '"^party%d+$"' in LUA,
    "켜고 끄기": 'command == "othertaunt"' in LUA and "TankAlertDB.otherTauntAlert == nil" in LUA,
}
for name, ok in lua_checks.items():
    cases.append((f"Lua {name}", ok, ok, True))

out = []
for name, ok, got, expected in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f"\n      기대 {expected}"))
fails = sum(1 for c in cases if not c[1])
out.append(f"기술 번호 읽기 셈: {'맞음' if reads_ok else '틀림'} {reads}")
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 읽기 셈 {'맞음' if reads_ok else '틀림'}")
print("\n".join(out))
sys.exit(0 if fails == 0 and reads_ok else 1)
