# 옮겨 온 모의: dock_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""Dock.lua 모의: 보이는(붙은) 창을 순서대로 본 창 오른쪽에 쌓고, 화면 아래(20 남김)를 넘으면 앞 줄에서
가장 넓은 창 오른쪽에 새 줄을 시작한다. Dock.lua의 ns.DockLayout과 같은 갈래.
화면 좌표는 UI 단위(아래가 0). 본 창: 왼쪽 48, 위 756, 폭 400(지금 저장된 자리).
tools/run_tests.py로 돌린다"""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

GAP, SIDE, BOTTOM = 6, 4, 20
MAIN_LEFT, MAIN_TOP, MAIN_W = 48, 756, 400


def layout(windows, undocked=(), top=MAIN_TOP):
    """windows: [(key, order, width, height, shown, fixed)] → {key: (left, top)}"""
    visible = [w for w in windows if w[4] and (w[5] or w[0] not in undocked)]
    visible.sort(key=lambda w: w[1])
    out = {}
    x, used, widest, previous = SIDE, 0, 0, None
    for key, order, width, height, shown, fixed in visible:
        if previous is not None and top is not None and top - used - GAP - height < BOTTOM:
            x = x + widest + SIDE
            used, widest, previous = 0, 0, None
        if previous is None:
            left, y = MAIN_LEFT + MAIN_W + x, top if top is not None else 0   # Lua는 앵커라 위치를 몰라도 된다
            used = height
        else:
            left, y = out[previous][0], out[previous][1] - prev_h - GAP
            used = used + GAP + height
        out[key] = (left, y)
        widest = max(widest, width)
        previous, prev_h = key, height
    return out


W = {  # key, order, width, height
    "masterLoot": (1, 360, 152), "rolls": (2, 320, 180), "lootRolls": (3, 360, 282),
    "claims": (4, 270, 300), "payout": (5, 400, 376),
}


def wins(shown, fixed=("claims",)):
    return [(k, o, w, h, k in shown, k in fixed) for k, (o, w, h) in W.items()]


results = []


def check(label, got, want):
    results.append((label, got == want, f"got {got}\n      want {want}"))


# 1. 하나만: 본 창 오른쪽 위 + 4
check("1 하나", layout(wins({"lootRolls"})), {"lootRolls": (452, 756)})
# 2. 열린 순서와 상관없이 정한 순서: 주사위(2)가 전리품 주사위(3) 위
check("2 순서", layout(wins({"lootRolls", "rolls"})), {"rolls": (452, 756), "lootRolls": (452, 756 - 180 - 6)})
# 3. 다섯 개 다: 756에서 152+6+180+6+282 = 626까지 한 줄(130 남음), 선입(300)은 넘쳐 새 줄,
#    새 줄 x = 452 + 가장 넓은 360 + 4 = 816, 정산은 그 아래
all5 = layout(wins(set(W)))
check("3 다섯 개", all5, {"masterLoot": (452, 756), "rolls": (452, 598), "lootRolls": (452, 412),
                       "claims": (816, 756), "payout": (816, 450)})
# 4. 떼어 둔 창(주사위)은 건너뛰고 나머지가 위로 붙는다. 선입은 떼지 않는다(fixed)
check("4 떼어 둔 창", layout(wins({"masterLoot", "rolls", "lootRolls"}), undocked={"rolls", "claims"}),
      {"masterLoot": (452, 756), "lootRolls": (452, 598)})
# 5. 본 창이 화면 아래쪽(위 400)에 있으면 더 일찍 새 줄
low = layout(wins({"rolls", "lootRolls"}), top=400)
check("5 낮은 본 창", low, {"rolls": (452, 400), "lootRolls": (452 + 320 + 4, 400)})
# 6. 본 창 위치를 모르면(아직 안 그려진 창) 줄을 넘기지 않는다
check("6 위치 모름", len(set(v[0] for v in layout(wins(set(W)), top=None).values())), 1)

out = []
for label, passed, detail in results:
    out.append(("PASS " if passed else "FAIL ") + label + ("" if passed else "\n      " + detail))
failed = [r for r in results if not r[1]]
out.append(f"ALL PASS ({len(results)} checks)" if not failed else f"{len(failed)} FAILED of {len(results)}")
print("\n".join(out))
print(out[-1])
sys.exit(1 if failed else 0)
