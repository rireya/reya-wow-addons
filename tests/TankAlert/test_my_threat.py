r"""TankAlert 내 위협 경보(CheckMyThreat)를 Lua와 같은 순서로 흉내 낸다(TankAlert.lua 2026-12-16).
내가 탱킹하지 않는 내 대상을 역할 TANK인 다른 사람이 잡고 있을 때, 내 raw 위협이 그 사람 raw의 90%에 닿으면
4번째 줄에 하늘색 "내 위협 높음! 이름 대비 92%"(소리는 준비 확인, 넘을 때 한 번, 한 사람당 10초), 80% 밑이면 지운다.
같은 줄에 다른 경보가 떠 있으면 덮지 않고 기다린다.
설계: docs/TankAlert/plans/2026-12-16-other-tank-alerts-design.md
사용법: python -I tests/TankAlert/test_my_threat.py"""
import pathlib
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
SCAN, MESSAGE_SECONDS = 0.25, 2.5
WARN, RESET, REPEAT = 90, 80, 10
TEXT = "내 위협 높음! %s 대비 %d%%"


def secret(v):
    return v is SECRET


def plain_number(v):
    return not secret(v) and isinstance(v, (int, float))


class Line:
    def __init__(self):
        self.shown, self.kind, self.text, self.hide_at = False, None, None, None


class Addon:
    def __init__(self, mode="auto", tank=True, alert=True):
        self.mode, self.tank, self.alert = mode, tank, alert
        self.in_group = True
        self.in_combat = True
        self.target_dead = False
        self.player_dead = False
        self.taunt_pending = False
        self.me = (False, 0)     # isTanking, raw
        # 다른 그룹원: 토큰 -> [역할, 이름, isTanking, raw]
        self.units = {"party1": ["TANK", "탱커", True, 1000], "party2": ["DAMAGER", "딜러", False, 0],
                      "party3": ["TANK", "방패", False, 0]}
        self.line = Line()
        self.warned = False
        self.shown = False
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

    def present(self, now, kind, text, keep):
        line = self.line
        line.shown, line.kind, line.text = True, kind, text
        line.hide_at = None if keep else now + MESSAGE_SECONDS

    def watching(self):
        return self.mode == "on" or (self.mode == "auto" and self.tank)

    def release(self):
        self.warned = False
        if self.shown:
            self.shown = False
            if self.line.kind == "myThreat":
                self.line.shown = False

    def check_my_threat(self, now):
        if not (self.alert and self.watching() and self.in_group and self.in_combat
                and not self.target_dead and not self.player_dead) or self.taunt_pending:
            self.release()
            return
        tanking, my_raw = self.me
        if secret(tanking) or tanking or not plain_number(my_raw) or my_raw <= 0:
            self.release()
            return
        holder, holder_raw = None, None
        for unit, (role, _name, unit_tanking, raw) in self.units.items():
            if role == "TANK" and not secret(unit_tanking) and unit_tanking:
                self.count_read("myThreatHolder", raw)
                if plain_number(raw) and raw > 0:
                    holder, holder_raw = unit, raw
                break
        if not holder:
            self.release()
            return
        percent = my_raw * 100 / holder_raw
        line = self.line
        if percent >= WARN:
            text = TEXT % (self.units[holder][1], int(percent))
            if line.kind == "myThreat" or not line.shown:
                if not self.warned:
                    self.warned, self.shown = True, True
                    self.present(now, "myThreat", text, True)
                    if self.can_alert(holder + "myThreat", now, REPEAT):
                        self.alerts.append((now, "myThreat", text))
                else:
                    self.shown = True
                    self.present(now, "myThreat", text, True)
        elif percent < RESET:
            self.release()
        elif self.shown and line.kind == "myThreat":
            self.present(now, "myThreat", TEXT % (self.units[holder][1], int(percent)), True)

    def scan(self, now):
        if self.line.hide_at is not None and now >= self.line.hide_at - 1e-9:
            self.line.shown, self.line.hide_at = False, None
        if self.mode == "off":
            self.release()
        else:
            self.check_my_threat(now)
        self.timeline[round(now, 2)] = (self.line.shown, self.line.kind, self.line.text) if self.line.shown \
            else (False,)

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        if kind == "mine":
            self.me = (self.me[0], args[0])
        elif kind == "me":
            self.me = args[0]
        elif kind == "unit":
            self.units[args[0]][2:] = list(args[1])
        elif kind == "alert":          # 같은 줄의 다른 경보(어그로 뺏김, 도발 실패)
            self.present(now, args[0], args[1], False)
        elif kind == "taunt":
            self.taunt_pending = args[0]
        elif kind == "target":
            self.warned = False
        elif kind == "regen":
            self.in_combat = False
        elif kind == "dead":
            self.target_dead = True
        elif kind == "playerDead":
            self.player_dead = True
        elif kind == "off":
            self.alert = False


def run(events, until=8.0, **opts):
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


def shown(text, kind="myThreat"):
    return (True, kind, text)


HIDDEN = (False,)
RISE = [(1.0, "mine", 500), (2.0, "mine", 850), (3.0, "mine", 920)]
FIRST = [(3.0, "myThreat", "내 위협 높음! 탱커 대비 92%")]

case("A 92%에 닿으면 하늘색 글자와 소리 한 번", run(RISE), FIRST,
     {2.0: HIDDEN, 3.0: shown("내 위협 높음! 탱커 대비 92%"), 5.0: shown("내 위협 높음! 탱커 대비 92%")})
case("B 떠 있는 동안 숫자만 고침(100% 넘어도)", run(RISE + [(4.0, "mine", 1050)]), FIRST,
     {4.0: shown("내 위협 높음! 탱커 대비 105%")})
case("C 80~90 사이는 숫자 고침, 80 밑이면 지움",
     run(RISE + [(4.0, "mine", 850), (5.0, "mine", 790)]), FIRST,
     {4.0: shown("내 위협 높음! 탱커 대비 85%"), 5.0: HIDDEN})
case("D 10초 안에 다시 넘으면 글자만", run(RISE + [(4.0, "mine", 700), (5.0, "mine", 910)]), FIRST,
     {5.0: shown("내 위협 높음! 탱커 대비 91%")})
case("E 10초 지나 다시 넘으면 소리", run(RISE + [(4.0, "mine", 700), (13.5, "mine", 910)], until=14),
     FIRST + [(13.5, "myThreat", "내 위협 높음! 탱커 대비 91%")])
case("F 딱 90%면 알림", run([(1.0, "mine", 900)]), [(1.0, "myThreat", "내 위협 높음! 탱커 대비 90%")])
case("G 딜러가 잡고 있으면 안 봄",
     run([(0.0, "unit", "party1", (False, 0)), (0.0, "unit", "party2", (True, 1000)), (1.0, "mine", 950)]), [])
case("H 내가 탱킹 중이면 안 봄(오프탱 경보 쪽)", run([(0.0, "me", (True, 950))]), [])
case("I1 내 위협 숨김", run([(0.0, "me", (False, SECRET))]), [])
case("I2 내 위협 0", run([(0.0, "me", (False, 0))]), [])
case("I3 내 탱킹 값 숨김", run([(0.0, "me", (SECRET, 950))]), [])
case("I4 위협 표에 없음(nil)", run([(0.0, "me", (None, None))]), [])
case("J 잡은 탱커의 위협이 숨김이면 안 봄", run([(0.0, "unit", "party1", (True, SECRET)), (1.0, "mine", 950)]), [])
case("K 탱킹 중이 아닌 다른 탱커는 비교하지 않음",
     run([(0.0, "unit", "party3", (False, 500)), (1.0, "mine", 600)]), [])
# 인계 직후: 어그로 뺏김이 먼저 뜨고, 그 글이 사라진 뒤 이 경보가 뜨며 그때 소리를 낸다.
case("L 같은 줄의 다른 경보는 덮지 않고 기다림",
     run([(1.0, "alert", "aggroLost", "어그로 뺏김! 탱커 (탱커)"), (1.0, "mine", 1000)]),
     [(3.5, "myThreat", "내 위협 높음! 탱커 대비 100%")],
     {1.0: shown("어그로 뺏김! 탱커 (탱커)", "aggroLost"), 3.25: shown("어그로 뺏김! 탱커 (탱커)", "aggroLost"),
      3.5: shown("내 위협 높음! 탱커 대비 100%")})
case("M 떠 있다가 다른 경보가 덮으면, 그 글이 사라진 뒤 소리 없이 다시 보임",
     run(RISE + [(4.0, "alert", "otherTauntMiss", "방패 (탱커) 도발 실패!")]), FIRST,
     {4.0: shown("방패 (탱커) 도발 실패!", "otherTauntMiss"), 6.5: shown("내 위협 높음! 탱커 대비 92%")})
case("N 내 도발 결과를 기다리는 중이면 조용",
     run([(1.0, "taunt", True), (1.0, "mine", 1000), (1.75, "taunt", False), (1.75, "me", (True, 1000))]), [])
case("O 대상을 바꾸면 새로 판단(10초 제한)", run(RISE + [(4.0, "target")]), FIRST,
     {4.0: shown("내 위협 높음! 탱커 대비 92%")})
case("P1 대상 죽음 → 지움", run(RISE + [(4.0, "dead")]), FIRST, {4.0: HIDDEN})
case("P2 전투 끝 → 지움", run(RISE + [(4.0, "regen")]), FIRST, {4.0: HIDDEN})
case("P3 내가 죽음 → 지움", run(RISE + [(4.0, "playerDead")]), FIRST, {4.0: HIDDEN})
case("P4 경보 끔 → 지움", run(RISE + [(4.0, "off")]), FIRST, {4.0: HIDDEN})
case("P5 내가 가져오면(탱킹) 지움", run(RISE + [(4.0, "me", (True, 1200))]), FIRST, {4.0: HIDDEN})
case("Q1 모드 끔", run(RISE, mode="off"), [])
case("Q2 자동인데 탱커 아님", run(RISE, tank=False), [])
case("Q3 경보 꺼 둠", run(RISE, alert=False), [])

# 잡은 탱커의 raw 읽기를 센다(틱마다 1번).
reads = run([(0.0, "mine", 500), (0.0, "unit", "party1", (True, SECRET))], until=1.0).reads
reads_ok = reads == {"instance.myThreatHolder.secret": 5}

# Lua가 설계와 같은 색·소리·문구·문턱을 쓰는지 본다.
LUA = (pathlib.Path(__file__).resolve().parents[2] / "addons" / "TankAlert" / "TankAlert.lua").read_text("utf-8")
alert = re.search(r"^\s*myThreat = \{([^}]*)\}", LUA, re.M)
body = alert.group(1) if alert else ""
func = re.search(r"^local function CheckMyThreat\(now\)\n(.*?)^end$", LUA, re.M | re.S)
func_body = func.group(1) if func else ""
lua_checks = {
    "줄 4": "line = 4" in body,
    "하늘색": "r = 0.3, g = 0.8, b = 1" in body,
    "준비 확인 소리": "sound = SOUNDKIT.READY_CHECK" in body,
    "문구 KO": 'MY_THREAT_HIGH = "내 위협 높음! %s 대비 %d%%"' in LUA,
    "문구 EN": 'MY_THREAT_HIGH = "My threat high! vs %s %d%%"' in LUA,
    "문턱 90/80, 10초": all(s in LUA for s in ("MY_THREAT_WARN_PERCENT = 90", "MY_THREAT_RESET_PERCENT = 80",
                                                 "MY_THREAT_REPEAT_SECONDS = 10")),
    "도발 결과 기다리는 중 조용": "tauntDeadline" in func_body,
    "켜고 끄기": 'command == "mythreat"' in LUA and "TankAlertDB.myThreatAlert == nil" in LUA,
    # 설정 페이지와 상태 안내(EN/KO)에 새 명령이 있다.
    "명령 안내": LUA.count("othertaunt, mythreat") >= 4,
}
for name, ok in lua_checks.items():
    cases.append((f"Lua {name}", ok, ok, True))

out = []
for name, ok, got, expected in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f"\n      기대 {expected}"))
fails = sum(1 for c in cases if not c[1])
out.append(f"잡은 탱커 위협 읽기 셈: {'맞음' if reads_ok else '틀림'} {reads}")
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 읽기 셈 {'맞음' if reads_ok else '틀림'}")
print("\n".join(out))
sys.exit(0 if fails == 0 and reads_ok else 1)
