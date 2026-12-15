r"""TankAlert 오프탱 위협 사전 경보(CheckOfftank)를 Lua와 같은 순서로 흉내 낸다(TankAlert.lua 2026-12-16).
지금 대상을 내가 탱킹하는 동안 역할 TANK인 다른 사람의 raw 위협이 내 raw의 90%에 닿으면 4번째 줄에 주황
"어그로 위험! 이름 92%"(소리는 넘을 때 한 번, 한 사람당 10초), 80% 아래면 지운다.
설계: docs/TankAlert/plans/2026-12-16-offtank-threat-design.md
사용법: python -I tests/TankAlert/test_offtank.py"""
import pathlib
import re
import sys
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
SCAN, MESSAGE_SECONDS = 0.25, 2.5
OFFTANK_WARN_PERCENT, OFFTANK_RESET_PERCENT, OFFTANK_REPEAT_SECONDS = 90, 80, 10
TEXT = "어그로 위험! %s %d%%"


def secret(v):
    return v is SECRET


def plain_number(v):
    return not secret(v) and isinstance(v, (int, float))


class Line:
    def __init__(self):
        self.shown, self.kind, self.text, self.hide_at = False, None, None, None


class Addon:
    def __init__(self, mode="auto", tank=True, offtank_alert=True):
        self.mode, self.tank, self.offtank_alert = mode, tank, offtank_alert
        self.in_group = True
        self.in_combat = True
        self.target = "mob1"
        self.target_dead = False
        self.player_dead = False
        self.me = (True, True, 1000)     # readable, isTanking, raw
        # 다른 그룹원: 토큰 -> 역할, 이름, raw
        self.units = {"party1": ["TANK", "탱커", 0], "party2": ["DAMAGER", "딜러", 0],
                      "party3": ["TANK", "방패", 0]}
        self.line = Line()
        self.warned = False
        self.shown = False
        self.repeat_until = {}
        self.reads = {}
        self.alerts = []      # (시각, 종류, 글, 소리) — 소리·기록이 난 경보
        self.timeline = {}    # 시각 -> (보임, 종류, 글)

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

    def hostile_target(self):
        return self.target is not None and not self.target_dead

    def release(self):
        self.warned = False
        if self.shown:
            self.shown = False
            if self.line.kind == "offtank":
                self.line.shown = False

    def check_offtank(self, now):
        if not (self.offtank_alert and self.watching() and self.in_group and self.in_combat
                and self.hostile_target() and not self.player_dead):
            self.release()
            return
        readable, tanking, my_raw = self.me
        if not (readable and tanking and plain_number(my_raw) and my_raw > 0):
            self.release()
            return
        top_unit, top_percent = None, 0
        for unit, (role, _name, raw) in self.units.items():
            if role == "TANK":
                self.count_read("offtankThreat", raw)
                if plain_number(raw):
                    percent = raw * 100 / my_raw
                    if percent > top_percent:
                        top_unit, top_percent = unit, percent
        if top_unit and top_percent >= OFFTANK_WARN_PERCENT:
            text = TEXT % (self.units[top_unit][1], int(top_percent))
            if not self.warned:
                self.warned, self.shown = True, True
                self.present(now, "offtank", text, True)
                if self.can_alert(top_unit + "offtank", now, OFFTANK_REPEAT_SECONDS):
                    self.alerts.append((now, "offtank", text, True))
            elif self.line.kind == "offtank" or not self.line.shown:
                self.shown = True
                self.present(now, "offtank", text, True)
        elif top_percent < OFFTANK_RESET_PERCENT:
            self.release()
        elif self.shown and self.line.kind == "offtank":
            self.present(now, "offtank", TEXT % (self.units[top_unit][1], int(top_percent)), True)

    def scan(self, now):
        if self.line.hide_at is not None and now >= self.line.hide_at - 1e-9:
            self.line.shown, self.line.hide_at = False, None
        if self.mode == "off":
            self.release()
        else:
            self.check_offtank(now)
        self.timeline[round(now, 2)] = (self.line.shown, self.line.kind, self.line.text) if self.line.shown \
            else (False,)

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        if kind == "raw":
            self.units[args[0]][2] = args[1]
        elif kind == "me":
            self.me = args[0]
        elif kind == "alert":          # 같은 줄의 다른 경보(도발 성공, 어그로 뺏김)
            self.present(now, args[0], args[1], False)
        elif kind == "target":
            self.target = args[0]
            self.warned = False
        elif kind == "regen":
            self.in_combat = False
        elif kind == "dead":
            self.target_dead = True
        elif kind == "playerDead":
            self.player_dead = True
        elif kind == "off":
            self.offtank_alert = False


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
    """alerts: 소리 난 경보 목록. at: {시각: 줄 상태} 몇 개를 같이 본다."""
    ok = addon.alerts == alerts
    got_at = {}
    for t, want in (at or {}).items():
        got_at[t] = addon.timeline.get(t)
        ok = ok and got_at[t] == want
    cases.append((name, ok, (addon.alerts, got_at), (alerts, at)))


def shown(text, kind="offtank"):
    return (True, kind, text)


HIDDEN = (False,)
RISE = [(1.0, "raw", "party1", 500), (2.0, "raw", "party1", 850), (3.0, "raw", "party1", 920)]

case("A 92%에 닿으면 주황 글자와 소리 한 번", run(RISE),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {2.0: HIDDEN, 3.0: shown("어그로 위험! 탱커 92%"), 5.0: shown("어그로 위험! 탱커 92%")})
case("B 떠 있는 동안 숫자만 고침(소리 없음)", run(RISE + [(4.0, "raw", "party1", 965)]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)], {4.0: shown("어그로 위험! 탱커 96%")})
case("C 80~90 사이는 떠 있고 숫자 고침, 80 아래면 지움",
     run(RISE + [(4.0, "raw", "party1", 850), (5.0, "raw", "party1", 790)]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: shown("어그로 위험! 탱커 85%"), 5.0: HIDDEN})
case("D 10초 안에 다시 넘으면 글자만",
     run(RISE + [(4.0, "raw", "party1", 700), (5.0, "raw", "party1", 910)]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)], {5.0: shown("어그로 위험! 탱커 91%")})
case("E 10초 지나 다시 넘으면 소리",
     run(RISE + [(4.0, "raw", "party1", 700), (13.5, "raw", "party1", 910)], until=14),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True), (13.5, "offtank", "어그로 위험! 탱커 91%", True)])
case("F 딱 90%면 알림", run([(1.0, "raw", "party1", 900)]), [(1.0, "offtank", "어그로 위험! 탱커 90%", True)])
case("G 딜러는 보지 않음", run([(1.0, "raw", "party2", 990)]), [], {1.0: HIDDEN})
case("H 두 탱커 중 높은 쪽", run([(1.0, "raw", "party1", 910), (1.0, "raw", "party3", 950)]),
     [(1.0, "offtank", "어그로 위험! 방패 95%", True)])
case("I 내가 탱킹 중이 아니면 조용", run([(0.0, "me", (True, False, 1000)), (1.0, "raw", "party1", 950)]), [])
case("J1 내 위협 숨김이면 조용", run([(0.0, "me", (True, True, SECRET)), (1.0, "raw", "party1", 950)]), [])
case("J2 내 위협 0이면 조용", run([(0.0, "me", (True, True, 0)), (1.0, "raw", "party1", 950)]), [])
case("K 오프탱 위협 숨김은 건너뜀", run([(1.0, "raw", "party1", SECRET), (1.0, "raw", "party3", 920)]),
     [(1.0, "offtank", "어그로 위험! 방패 92%", True)])
# 같은 줄에 다른 경보가 뜨면 숫자 고침으로 덮지 않는다. 그 경보가 사라지면 다시 보인다.
case("L 도발 성공 글은 덮지 않음",
     run(RISE + [(4.0, "alert", "tauntHit", "도발 성공"), (5.0, "raw", "party1", 950)]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: shown("도발 성공", "tauntHit"), 5.0: shown("도발 성공", "tauntHit"),
      6.5: shown("어그로 위험! 탱커 95%")})
case("M 뺏기면 어그로 뺏김 글을 지우지 않음",
     run(RISE + [(4.0, "me", (True, False, 1000)), (4.0, "alert", "aggroLost", "어그로 뺏김! 탱커 → 도발")]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: shown("어그로 뺏김! 탱커 → 도발", "aggroLost"), 6.5: HIDDEN})
case("N 뺏겼다 되찾았는데 여전히 높으면 다시 띄움(10초 안이라 글자만)",
     run(RISE + [(4.0, "me", (True, False, 1000)), (5.0, "me", (True, True, 1000))], until=14),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: HIDDEN, 5.0: shown("어그로 위험! 탱커 92%"), 14.0: shown("어그로 위험! 탱커 92%")})
case("O 대상을 바꾸면 새로 알림(글자, 10초 제한)", run(RISE + [(4.0, "target", "mob2")]),
     [(3.0, "offtank", "어그로 위험! 탱커 92%", True)], {4.0: shown("어그로 위험! 탱커 92%")})
case("P1 대상 죽음 → 지움", run(RISE + [(4.0, "dead")]), [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: HIDDEN})
case("P2 전투 끝 → 지움", run(RISE + [(4.0, "regen")]), [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: HIDDEN})
case("P3 내가 죽음 → 지움", run(RISE + [(4.0, "playerDead")]), [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: HIDDEN})
case("P4 경보 끔 → 지움", run(RISE + [(4.0, "off")]), [(3.0, "offtank", "어그로 위험! 탱커 92%", True)],
     {4.0: HIDDEN})
case("Q1 모드 끔", run(RISE, mode="off"), [])
case("Q2 자동인데 탱커 아님", run(RISE, tank=False), [])
case("Q3 경보 꺼 둠", run(RISE, offtank_alert=False), [])

# 오프탱 raw 읽기를 센다(설계: 확인용 기록). 탱커 둘이라 틱마다 2번.
reads = run([(0.0, "raw", "party3", SECRET)], until=1.0).reads
reads_ok = reads.get("instance.offtankThreat.plain") == 5 and reads.get("instance.offtankThreat.secret") == 5

# Lua가 설계와 같은 색·소리·문구를 쓰는지 본다.
LUA = (pathlib.Path(__file__).resolve().parents[2] / "addons" / "TankAlert" / "TankAlert.lua").read_text("utf-8")
alert = re.search(r"^\s*offtank = \{([^}]*)\}", LUA, re.M)
body = alert.group(1) if alert else ""
lua_checks = {
    "줄 4": "line = 4" in body,
    "주황": "r = 1, g = 0.5, b = 0" in body,
    "준비 확인 소리": "sound = SOUNDKIT.READY_CHECK" in body,
    "문구": 'OFFTANK_NEAR = "어그로 위험! %s %d%%"' in LUA,
    "문턱 90/80, 10초": all(s in LUA for s in ("OFFTANK_WARN_PERCENT = 90", "OFFTANK_RESET_PERCENT = 80",
                                                 "OFFTANK_REPEAT_SECONDS = 10")),
}
for name, ok in lua_checks.items():
    cases.append((f"Lua {name}", ok, ok, True))

out = []
for name, ok, got, expected in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {got}" + ("" if ok else f"\n      기대 {expected}"))
fails = sum(1 for c in cases if not c[1])
out.append(f"오프탱 위협 읽기 셈: {'맞음' if reads_ok else '틀림'} {reads}")
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 읽기 셈 {'맞음' if reads_ok else '틀림'}")
print("\n".join(out))
sys.exit(0 if fails == 0 and reads_ok else 1)
