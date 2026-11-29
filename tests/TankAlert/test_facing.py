# 옮겨 온 모의: behind_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
r"""TankAlert '뒤 맞음 경보' 판단을 Lua와 같은 순서로 흉내 낸다(TankAlert.lua 2026-11-28).
틱(0.25초)마다 Scan의 CheckBehind, 그 사이 이벤트(오류, 평타, 대상 바뀜, 전투 끝, 자동 공격 켬/끔).
사용법: python -I behind_sim.py <결과 파일>"""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

SECRET = object()
MESSAGE_SECONDS, REPEAT_SECONDS, SCAN = 2.5, 3, 0.25
FACING_ERRORS = {"ERR_BADATTACKFACING", "SPELL_FAILED_UNIT_NOT_INFRONT"}
TOO_FAR_ERRORS = {"ERR_BADATTACKPOS"}
G = {"ERR_BADATTACKFACING": "잘못된 방향", "SPELL_FAILED_UNIT_NOT_INFRONT": "대상이 앞에 있어야",
     "ERR_BADATTACKPOS": "너무 멂", "ERR_OUT_OF_RAGE": "분노 부족"}
TYPE_NAMES = {50: "ERR_BADATTACKFACING", 51: "ERR_BADATTACKPOS", 52: "ERR_OUT_OF_RAGE"}


def secret(v):
    return v is SECRET


class Addon:
    def __init__(self, swing_watched=True, mode="auto", behind_alert=True, tank=True):
        self.facing_error_at = None
        self.swing_at = None
        self.behind_shown = False
        self.swing_watched = swing_watched
        self.mode, self.behind_alert, self.tank = mode, behind_alert, tank
        self.repeat_until = {}
        self.reads = {}
        self.log, self.sounds, self.timeline = [], [], []
        # 바깥 상태
        self.attacking = True
        self.moving = False
        self.target = "mob1"
        self.target_dead = False
        self.threat = (True, True)   # readable, isTanking

    # --- Lua와 같은 함수 ---
    def count_read(self, name, value):
        state = "secret" if secret(value) else "empty" if value is None else "plain"
        key = f"instance.{name}.{state}"
        self.reads[key] = self.reads.get(key, 0) + 1

    def error_in(self, names, message_type, message):
        if not secret(message_type) and isinstance(message_type, int):
            name = TYPE_NAMES.get(message_type)
            if name is not None and name in names:
                return True
        if secret(message) or not isinstance(message, str):
            return False
        return any(message == G.get(key) for key in names)

    def on_error_message(self, now, message_type, message):
        self.count_read("errorMessage", message)
        if self.error_in(FACING_ERRORS, message_type, message):
            self.count_read("facingError", message)
            self.facing_error_at = now
        elif self.error_in(TOO_FAR_ERRORS, message_type, message):
            self.facing_error_at = None

    def is_target_behind(self, now):
        if self.facing_error_at is None or (self.swing_at or 0) > self.facing_error_at:
            return False
        return now - self.facing_error_at < MESSAGE_SECONDS or (self.swing_watched and self.attacking)

    def can_alert(self, key, now, seconds):
        if now < self.repeat_until.get(key, 0):
            return False
        self.repeat_until[key] = now + seconds
        return True

    def set_behind_warning(self, show, now):
        if show and not self.behind_shown:
            self.behind_shown = True
            if self.can_alert("behind", now, REPEAT_SECONDS):
                self.sounds.append(now)
                self.log.append(now)
            self.timeline.append(("show", now))
        elif not show and self.behind_shown:
            self.behind_shown = False
            self.timeline.append(("hide", now))

    def watching(self):
        return self.mode == "on" or (self.mode == "auto" and self.tank)

    def hostile_target(self):
        return self.target is not None and not self.target_dead

    def check_behind(self, now):
        show = False
        if self.mode == "off":
            self.set_behind_warning(False, now)
            return
        if self.behind_alert and self.watching() and self.is_target_behind(now) and self.hostile_target() \
                and not self.moving:
            readable, tanking = self.threat
            show = bool(readable and tanking)
        self.set_behind_warning(show, now)

    # --- 이벤트 ---
    def event(self, now, kind, *args):
        if kind == "error":
            self.on_error_message(now, *args)
        elif kind == "swing":
            self.count_read("swing", 2.6)
            self.swing_at = now
        elif kind == "target":
            self.target = args[0]
            self.facing_error_at = None
        elif kind == "regen":
            self.facing_error_at = None
        elif kind == "attack":
            self.attacking = args[0]
        elif kind == "move":
            self.moving = args[0]
        elif kind == "threat":
            self.threat = args[0]
        elif kind == "dead":
            self.target_dead = True


def run(events, until=10.0, **opts):
    addon = Addon(**opts)
    events = sorted(events, key=lambda e: e[0])
    t, i = 0.0, 0
    while t <= until + 1e-9:
        while i < len(events) and events[i][0] <= t + 1e-9:
            addon.event(*events[i])
            i += 1
        addon.check_behind(round(t, 2))
        t += SCAN
    return addon


FACE = ("error", 50, G["ERR_BADATTACKFACING"])
SPELL_FACE = ("error", 99, G["SPELL_FAILED_UNIT_NOT_INFRONT"])
cases = []


def case(name, addon, timeline, sounds, logs=None):
    ok = addon.timeline == timeline and addon.sounds == sounds and (logs is None or addon.log == logs)
    cases.append((name, ok, addon.timeline, addon.sounds, addon.log))


# A. 서서 뒤를 맞다가 6초에 돌아서 6.1초에 평타 → 1.0에 뜨고 6.25에 사라짐, 소리 한 번
case("A 서서 맞다가 돌아섬", run([(1.0, *FACE), (6.1, "swing")]), [("show", 1.0), ("hide", 6.25)], [1.0])
# B. 바로 고침(1.4초 평타) → 1.5에 사라짐
case("B 바로 고침", run([(1.0, *FACE), (1.4, "swing")]), [("show", 1.0), ("hide", 1.5)], [1.0])
# C. 움직이는 동안 오류 → 멈춘 3.0에 뜸(평타 없음)
case("C 움직이다 멈춤", run([(0.5, "move", True), (1.0, *FACE), (3.0, "move", False)]), [("show", 3.0)], [3.0])
# D. 탱킹 중이 아님 → 안 뜸
case("D 탱킹 아님", run([(0.0, "threat", (True, False)), (1.0, *FACE)]), [], [])
# E. 자동 공격 꺼짐 + 기술 방향 오류 → 1.0~3.5
case("E 기술 오류만", run([(0.0, "attack", False), (1.0, *SPELL_FACE)]), [("show", 1.0), ("hide", 3.5)], [1.0])
# F. 오류가 0.5초마다 계속(평타 없음) → 계속 떠 있음, 소리 한 번
case("F 오류 연속", run([(1.0 + 0.5 * k, *FACE) for k in range(12)]), [("show", 1.0)], [1.0])
# G. 섰다 움직이기 반복 → 소리는 1.0과 5.5
case("G 섰다 움직이기", run([(1.0, *FACE), (1.5, "move", True), (2.0, "move", False), (2.5, "move", True),
                          (3.0, "move", False), (5.0, "move", True), (5.5, "move", False)]),
     [("show", 1.0), ("hide", 1.5), ("show", 2.0), ("hide", 2.5), ("show", 3.0), ("hide", 5.0), ("show", 5.5)],
     [1.0, 5.5], [1.0, 5.5])
# H. 대상이 멀어짐(ERR_BADATTACKPOS) → 2.0에 사라짐
case("H 멀어짐", run([(1.0, *FACE), (2.0, "error", 51, G["ERR_BADATTACKPOS"])]), [("show", 1.0), ("hide", 2.0)], [1.0])
# I. 대상 바뀜 → 3.0에 사라짐
case("I 대상 바뀜", run([(1.0, *FACE), (3.0, "target", "mob2")]), [("show", 1.0), ("hide", 3.0)], [1.0])
# J. 전투 끝 → 3.0에 사라짐
case("J 전투 끝", run([(1.0, *FACE), (3.0, "regen")]), [("show", 1.0), ("hide", 3.0)], [1.0])
# K. 모드 끔 / 경보 끔 → 안 뜸
case("K1 모드 끔", run([(1.0, *FACE)], mode="off"), [], [])
case("K2 경보 끔", run([(1.0, *FACE)], behind_alert=False), [], [])
case("K3 탱커 아님(자동)", run([(1.0, *FACE)], tank=False), [], [])
case("K4 항상 켬(탱커 아님)", run([(1.0, *FACE), (2.0, "swing")], mode="on", tank=False),
     [("show", 1.0), ("hide", 2.0)], [1.0])
# L. 평타 신호 없음 → 오류 뒤 2.5초만
case("L 평타 신호 없음", run([(1.0, *FACE)], swing_watched=False), [("show", 1.0), ("hide", 3.5)], [1.0])
# M. 오류 글과 종류가 숨김 → 못 알아봄, 숨김으로 셈
m = run([(1.0, "error", SECRET, SECRET)])
case("M 숨김 오류", m, [], [])
# N1. 종류 이름으로만(글 숨김) / N2. 글로만(종류 모름)
case("N1 이름으로 알아봄", run([(1.0, "error", 50, SECRET), (2.0, "swing")]), [("show", 1.0), ("hide", 2.0)], [1.0])
case("N2 글로 알아봄", run([(1.0, "error", 999, G["ERR_BADATTACKFACING"]), (2.0, "swing")]),
     [("show", 1.0), ("hide", 2.0)], [1.0])
# O. 위협 값 숨김 → 안 뜸
case("O 위협 숨김", run([(0.0, "threat", (False, None)), (1.0, *FACE)]), [], [])
# P. 대상 죽음 → 사라짐
case("P 대상 죽음", run([(1.0, *FACE), (4.0, "dead")]), [("show", 1.0), ("hide", 4.0)], [1.0])
# Q. 평타와 오류가 같은 시각 → 아직 뒤로 봄(평타가 오류보다 늦어야 앞)
case("Q 같은 시각", run([(1.0, *FACE), (1.0, "swing")], until=3.0), [("show", 1.0)], [1.0])
# R. 다른 오류(분노 부족)는 상관없음
case("R 다른 오류", run([(1.0, "error", 52, G["ERR_OUT_OF_RAGE"])]), [], [])

# /tankalert 확인 줄 셈(ShowStatus와 같은 방식)
def status_counts(reads):
    unreadable = facing = unreadable_errors = 0
    for key, count in reads.items():
        if ".secret" in key:
            unreadable += count
        if ".facingError." in key:
            facing += count
        elif ".errorMessage.secret" in key:
            unreadable_errors += count
    return unreadable, facing, unreadable_errors

f_counts = status_counts(run([(1.0 + 0.5 * k, *FACE) for k in range(12)]).reads)
m_counts = status_counts(m.reads)

out = []
for name, ok, timeline, sounds, log in cases:
    out.append(f"{'PASS' if ok else 'FAIL'}  {name}: {timeline} 소리 {sounds} 기록 {log}")
out.append(f"확인 줄 F(오류 12번): 못 읽은 값 {f_counts[0]}, 방향 오류 읽음 {f_counts[1]}, 못 읽은 오류 {f_counts[2]}")
out.append(f"확인 줄 M(숨김 1번): 못 읽은 값 {m_counts[0]}, 방향 오류 읽음 {m_counts[1]}, 못 읽은 오류 {m_counts[2]}")
fails = sum(1 for c in cases if not c[1])
counts_ok = f_counts == (0, 12, 0) and m_counts == (1, 0, 1)
out.append(f"결과: {len(cases) - fails}/{len(cases)} 통과, 확인 줄 {'맞음' if counts_ok else '틀림'}")
print("\n".join(out))
print(out[-1])
sys.exit(0 if fails == 0 and counts_ok else 1)
