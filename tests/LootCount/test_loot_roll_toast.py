"""전리품 주사위 저절로 닫기와 템마다 토스트 모의(2026-12-06): addons/LootCount/GameRolls.lua의 같은 이름 함수를
같은 갈래로 흉내 낸다(이름은 snake_case). 묶음이 끝났는지(BatchFinished), 닫을 시각(AutoCloseStep), 토스트를
띄울지(ShouldToast), 토스트 오른쪽 글(ToastResult), 쌓기(AddToast, VisibleToasts, ToastAlpha).
설계: docs/LootCount/plans/2026-12-06-loot-roll-autoclose-toast-design.md. 이름은 모두 지어낸 것이다."""
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402


STALE_SECONDS = 300      # 이만큼 지나도 결과가 없으면 결과를 받지 못한 판이다(GameRolls.lua STALE_SECONDS)
MOUSE_GRACE = 2          # 마우스를 창에서 뗀 뒤 더 기다리는 초
TOAST_RECENT = 30        # 끝난 지 이만큼 안의 판만 토스트로 띄운다
TOAST_SECONDS = 8        # 토스트가 보이는 초
TOAST_FADE = 0.5         # 마지막 이만큼 동안 흐려진다
MAX_TOASTS = 5
CHOICE = {"need": "입찰", "transmog": "형상변환", "greed": "차비", "de": "마력 추출", "pass": "포기", "unknown": "모름"}
ALL_PASSED = "모두 포기"


# --- GameRolls.lua와 같은 갈래 ---
def stale(d, now):
    return not d["done"] and now - d["at"] > STALE_SECONDS


def batch_finished(batch, now):
    """BatchFinished: 묶음의 판이 모두 끝났다(승자, 모두 포기, 또는 5분 동안 결과 없음)."""
    return bool(batch) and all(d["done"] or stale(d, now) for d in batch)


def auto_close_step(state, finished, now, mouse_over, delay):
    """AutoCloseStep: 1초마다 부른다. state = {auto: 저절로 뜬 창인지, closeAt: 닫을 시각}. 닫을 때 True."""
    if not state["auto"] or delay <= 0 or not finished:
        state["closeAt"] = None
        return False
    if state["closeAt"] is None:
        state["closeAt"] = now + delay
        return False
    if mouse_over:
        state["closeAt"] = max(state["closeAt"], now + MOUSE_GRACE)
        return False
    if now >= state["closeAt"]:
        state["closeAt"] = None
        return True
    return False


def should_toast(d, now, gold, enabled, toasted):
    """ShouldToast: 설정 켜짐, 골팟 아님, 끝난 굴린 판, 아직 안 띄움, 끝난 지 TOAST_RECENT초 안."""
    return bool(enabled is not False and not gold and d["done"] and d.get("rolled") and not toasted
                and now - (d.get("doneAt") or 0) <= TOAST_RECENT)


def toast_result(d):
    """ToastResult: "이름 (입찰 87)", 모르면 이름만, 모두 포기면 "모두 포기", 결과가 없으면 None(색은 흉내 내지 않는다)."""
    winner = next((p for p in d.get("players") or [] if p["key"] == d.get("winner")), None)
    if winner:
        parts = []
        if winner.get("choice") and winner["choice"] != "wait":
            parts.append(CHOICE.get(winner["choice"], CHOICE["unknown"]))
        if winner.get("roll") is not None:
            parts.append(str(winner["roll"]))
        detail = " ".join(parts)
        return winner["name"] + (" (" + detail + ")" if detail else "")
    if d.get("allPassed"):
        return ALL_PASSED
    return None


def add_toast(toasts, item, now):
    """AddToast: 새 장을 넣고, MAX_TOASTS장을 넘으면 가장 오래된 것부터 지운다."""
    toasts.append({"item": item, "until": now + TOAST_SECONDS})
    while len(toasts) > MAX_TOASTS:
        toasts.pop(0)


def visible_toasts(toasts, now, hovered):
    """VisibleToasts: 올려 둔 장은 지금+1초까지 늘리고, 끝난 장은 지운다. 놓는 차례로 돌려준다: 첫 자리에 가장
    오래된 장, 새 장은 고른 방향으로 이어 붙는다(2026-12-06 사용자 요청 뒤. 처음에는 새것이 맨 위였다)."""
    for toast in toasts:
        if toast["item"] in hovered:
            toast["until"] = max(toast["until"], now + 1)
    toasts[:] = [toast for toast in toasts if toast["until"] > now]
    return list(toasts)


TOAST_STEP = 32          # 토스트 높이 28 + 사이 4


def toast_offset(index, grow):
    """ToastOffset: 놓는 차례 index(1부터)인 장의 첫 자리에서 떨어진 높이. grow "up"이면 위로, 그 밖은 아래로."""
    step = (index - 1) * TOAST_STEP
    return step if grow == "up" else -step


def toast_alpha(until, now):
    left = until - now
    return 1 if left >= TOAST_FADE else max(left / TOAST_FADE, 0)


def drop(done=False, at=0, **extra):
    return {"done": done, "at": at, **extra}


def player(name, choice=None, roll=None):
    return {"key": name, "name": name, "choice": choice, "roll": roll}


# --- 시험 ---
def test_batch_finished():
    assert batch_finished([drop(True), drop(True)], 100)
    assert not batch_finished([drop(True), drop(False, at=90)], 100), "굴리는 중인 판이 있다"
    assert batch_finished([drop(True), drop(False, at=0)], 400), "5분 동안 결과가 없는 판은 끝난 것으로 본다"
    assert not batch_finished([], 100), "묶음이 없다"


def test_auto_close_counts_from_finish():
    state = {"auto": True, "closeAt": None}
    assert auto_close_step(state, True, 100, False, 10) is False and state["closeAt"] == 110
    assert auto_close_step(state, True, 105, False, 10) is False and state["closeAt"] == 110
    assert auto_close_step(state, True, 110, False, 10) is True and state["closeAt"] is None


def test_auto_close_waits_for_mouse():
    state = {"auto": True, "closeAt": 110}
    assert auto_close_step(state, True, 111, True, 10) is False and state["closeAt"] == 113, "올려 둔 동안 + 2초"
    assert auto_close_step(state, True, 112, False, 10) is False
    assert auto_close_step(state, True, 113, False, 10) is True


def test_auto_close_only_auto_and_enabled():
    manual = {"auto": False, "closeAt": None}
    assert auto_close_step(manual, True, 100, False, 10) is False and manual["closeAt"] is None, "직접 연 창"
    off = {"auto": True, "closeAt": None}
    assert auto_close_step(off, True, 100, False, 0) is False and off["closeAt"] is None, "설정 끄기"


def test_auto_close_resets_on_new_roll():
    state = {"auto": True, "closeAt": 110}
    assert auto_close_step(state, False, 105, False, 10) is False and state["closeAt"] is None, "새 판이 시작됐다"


def test_should_toast():
    done = drop(True, doneAt=100, rolled=True)
    assert should_toast(done, 105, False, None, False), "기본 설정, 방금 끝난 굴린 판"
    assert not should_toast(done, 105, False, False, False), "설정 끄기"
    assert not should_toast(done, 105, True, None, False), "골팟 화면"
    assert not should_toast(dict(done, rolled=False), 105, False, None, False), "전리품 담당자가 나눠 준 템"
    assert not should_toast(done, 105, False, None, True), "이미 띄운 판"
    assert not should_toast(done, 131, False, None, False), "끝난 지 30초가 지난 지난 결과"
    assert not should_toast(drop(False, rolled=True), 105, False, None, False), "아직 굴리는 중"


def test_toast_result():
    won = drop(True, winner="Arden Vale", players=[player("Arden Vale", "need", 87), player("Jiho", "greed", 54)])
    assert toast_result(won) == "Arden Vale (입찰 87)"
    assert toast_result(drop(True, winner="Jiho", players=[player("Jiho", None, 41)])) == "Jiho (41)"
    assert toast_result(drop(True, winner="Jiho", players=[player("Jiho", "wait")])) == "Jiho", "고른 것을 모르면 이름만"
    assert toast_result(drop(True, allPassed=True, players=[])) == "모두 포기"
    assert toast_result(drop(False, players=[])) is None


def test_toasts_stack_from_anchor_max_five():
    toasts = []
    for second in range(7):
        add_toast(toasts, "템%d" % second, second)
    assert [t["item"] for t in visible_toasts(toasts, 7, set())] == ["템2", "템3", "템4", "템5", "템6"], \
        "첫 자리에 가장 오래된 장, 새 장은 고른 방향으로 이어 붙는다(떠 있는 장은 움직이지 않는다)"
    assert len(toasts) == 5, "5장을 넘으면 가장 오래된 것부터 지운다"


def test_toasts_expire_unless_hovered():
    toasts = []
    add_toast(toasts, "가", 0)
    add_toast(toasts, "나", 1)
    assert [t["item"] for t in visible_toasts(toasts, 8.5, {"가"})] == ["가", "나"], "올려 둔 장은 지금+1초까지 늘어난다"
    assert [t["item"] for t in visible_toasts(toasts, 9.2, set())] == ["가"], "나는 9초에 끝났다"
    assert visible_toasts(toasts, 20, set()) == []


def test_toast_offsets_follow_direction():
    assert toast_offset(1, "down") == 0 and toast_offset(3, "down") == -64, "아래로: 첫 자리에서 32씩 아래"
    assert toast_offset(1, "up") == 0 and toast_offset(3, "up") == 64, "위로: 첫 자리에서 32씩 위"
    assert toast_offset(2, None) == -32, "설정이 없으면 아래로"


def test_toast_alpha_fades_in_last_half_second():
    assert toast_alpha(10, 5) == 1 and toast_alpha(10, 9.5) == 1
    assert toast_alpha(10, 9.75) == 0.5 and toast_alpha(10, 10) == 0


if __name__ == "__main__":
    testkit.main(globals())
