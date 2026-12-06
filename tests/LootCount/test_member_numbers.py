"""본 창 사람 번호 모의(2026-12-06, 사용자 요청 "이름 왼쪽에 번호도 써줘"): addons/LootCount/LootCount.lua의
줄 번호(Refresh), 격자 칸 번호(view.FillGrid), 격자 칸 배치(view.NewCell의 자리)를 같은 갈래로 흉내 낸다.
번호는 정렬된 목록의 차례(파티 순서 또는 득 적은 순)다."""
import math
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

GRID_ROWS = 20
# 격자 칸 배치(LootCount.lua view 표와 같아야 한다). 2026-12-06 번호 칸을 넣으면서 이름 폭(68)은 지키고 템 아이콘을
# 3개에서 2개로 줄였다. 칸 폭은 188.
CELL = {
    "NUM_X": 2, "NUM_W": 14,
    "NAME_X": 18, "NAME_W": 68,
    "RES_X": 90, "ICON": 14,
    "COUNT_X": 106, "COUNT_W": 28,
    "ICON_X": 140, "ICONS": 2,
    "MORE_W": 16,
}


# --- LootCount.lua와 같은 갈래 ---
def row_position(index, scroll):
    """Refresh의 줄 번호: 보이는 줄 차례 + 내린 줄 수."""
    return index + scroll


def grid_position(slot, people, scroll):
    """view.FillGrid의 칸 번호: 왼쪽 칸 위에서 아래, 이어서 오른쪽 칸(두 칸이 함께 내려간다)."""
    total = math.ceil(people / 2)
    line = (slot - 1) % GRID_ROWS + 1
    return (total if slot > GRID_ROWS else 0) + scroll + line


def cell_spans():
    """view.NewCell의 자리: (이름, 왼쪽, 오른쪽)."""
    c = CELL
    icons_end = c["ICON_X"] + c["ICONS"] * (c["ICON"] + 2) - 2
    more_x = icons_end + 2
    return [
        ("number", c["NUM_X"], c["NUM_X"] + c["NUM_W"]),
        ("name", c["NAME_X"], c["NAME_X"] + c["NAME_W"]),
        ("reserve", c["RES_X"], c["RES_X"] + c["ICON"]),
        ("count", c["COUNT_X"], c["COUNT_X"] + c["COUNT_W"]),
        ("icons", c["ICON_X"], icons_end),
        ("more", more_x, more_x + c["MORE_W"]),
    ]


# --- 시험 ---
def test_row_numbers_follow_scroll():
    assert row_position(1, 0) == 1 and row_position(5, 0) == 5
    assert row_position(1, 3) == 4, "줄 목록을 3줄 내리면 첫 줄은 4번"


def test_grid_numbers_column_major():
    assert [grid_position(s, 40, 0) for s in (1, 20, 21, 40)] == [1, 20, 21, 40], "왼쪽 칸 1~20, 오른쪽 칸 21~40"
    assert grid_position(21, 30, 0) == 16, "30명이면 오른쪽 칸은 16번부터"
    assert grid_position(1, 42, 1) == 2 and grid_position(21, 42, 1) == 23, "두 칸이 함께 내려간다"


def test_cell_layout_fits_and_does_not_overlap():
    spans = cell_spans()
    assert spans[0][1] == 2 and spans[-1][2] <= 188, spans
    for (name_a, _, end_a), (name_b, start_b, _) in zip(spans, spans[1:]):
        assert end_a <= start_b, ("겹침", name_a, name_b, spans)


if __name__ == "__main__":
    testkit.main(globals())
