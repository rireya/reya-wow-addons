"""본 창 사람 번호 모의(2026-12-07, 사용자 요청 "항상 숫자는 파티 기준 숫자여야되. (득 순서로 해도)"):
addons/LootCount/LootCount.lua의 view.SeatNumbers, PresentKeys, BuildRows의 번호·자리 갈래, RunTest의 테스트 자리,
줄·격자 칸 배치(view 표)를 같은 갈래로 흉내 낸다. 설계: docs/LootCount/plans/2026-12-07-member-numbers-design.md

번호는 지금 그룹의 자리 번호다. 공격대는 (파티 - 1) x 5 + 파티 안 차례(룰북의 "/주사위 N"), 5인은 1~5.
정렬과 스크롤에 따라 바뀌지 않는다. 12-06에는 정렬된 목록의 차례였다. 이름은 모두 지어낸 것이다."""
import math
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

LUA = REPO / "addons" / "LootCount" / "LootCount.lua"

# 칸 배치. LootCount.lua view 표와 같아야 한다(test_layout_matches_lua가 본다). 2026-12-07 번호를 밝고 크게(줄 12, 격자 11)
# 하면서 번호 칸을 왼쪽 여백 쪽으로 넓혔다. 이름 칸 폭은 그대로다.
ROW = {"NUM_X": 0, "NUM_W": 20, "NAME_X": 22, "NAME_W": 100}   # 줄 왼쪽 기준. 전에는 번호 4~20
CELL = {
    "NUM_X": 0, "NUM_W": 17,            # 전에는 2~16
    "NAME_X": 19, "NAME_W": 68,         # 전에는 18~86
    "RES_X": 90, "ICON": 14,
    "COUNT_X": 106, "COUNT_W": 28,
    "ICON_X": 140, "ICONS": 2,
    "MORE_W": 16,
}


# --- LootCount.lua와 같은 갈래 ---
def roster_slot(unit, position, subgroup):
    """view.RosterSlot(test_member_sort.py와 같다): 공격대는 파티 x 100 + 공격대 번호, 그 밖은 차례."""
    found = re.match(r"^raid(\d+)$", unit)
    if found and isinstance(subgroup, int):
        return subgroup * 100 + int(found.group(1))
    return position


def seat_numbers(seats):
    """view.SeatNumbers: seats는 그룹 차례의 (key, slot). 파티(slot // 100)가 있으면 (파티 - 1) x 5 + 파티 안 차례,
    없으면(5인, 파티 번호 못 읽음) 차례. key가 None인 자리(이름 못 읽음)도 센다."""
    numbers, filled = {}, {}
    for key, slot in seats:
        group = slot // 100
        filled[group] = filled.get(group, 0) + 1
        if key is not None:
            numbers[key] = (group - 1) * 5 + filled[group] if group > 0 else filled[group]
    return numbers


def present_keys(roster):
    """PresentKeys: roster는 GroupUnits 차례의 (unit, key, subgroup), None이면 그룹이 아니다(raid 유닛이면 공격대).
    돌려주는 값: (키 -> 지금 자리, 키 -> 번호), 그룹이 아니면 (None, None). 공격대에서 파티 번호를 하나라도 못 읽으면
    번호는 None이다(틀린 번호보다 빈칸)."""
    if roster is None:
        return None, None
    raid = any(unit.startswith("raid") for unit, _, _ in roster)
    present, seats, unread = {}, [], False
    for position, (unit, key, subgroup) in enumerate(roster, start=1):
        slot = roster_slot(unit, position, subgroup)
        unread = unread or (raid and slot < 100)
        seats.append((key, slot))
        if key is not None:
            present[key] = slot
    return present, None if unread else seat_numbers(seats)


def build_rows(members, view_index, roster, test=False):
    """BuildRows의 번호·자리 갈래. members: 키 -> {slot(적어 둔 자리), absent(테스트), count}.
    테스트는 나가지 않은 가짜 파티원을 자리 차례로 센다. 지금 기록 화면(view_index 0)은 지금 그룹과 맞추고,
    다음 판 화면(-1)은 번호만 맞춘다(흐리게 하지 않는다). 지난 기록은 번호가 없다."""
    present, numbers = None, None
    if test:
        seats = sorted(((key, m["slot"]) for key, m in members.items()
                        if not m.get("absent") and m.get("slot") is not None), key=lambda seat: seat[1])
        numbers = seat_numbers(seats)
    elif view_index == 0:
        present, numbers = present_keys(roster)
    elif view_index == -1:
        numbers = present_keys(roster)[1]
    rows = []
    for key, m in members.items():
        if test:
            here, slot = not m.get("absent"), None
        else:
            slot = present.get(key) if present is not None else None
            here = present is None or slot is not None
        rows.append({"key": key, "present": here, "slot": slot, "number": (numbers or {}).get(key),
                     "member_slot": m.get("slot"), "count": m.get("count", 0)})
    return rows


def fake_slot(order, raid):
    """RunTest의 자리: 들어온 차례. 공격대 테스트는 5명씩 파티로 나눈다."""
    return math.ceil(order / 5) * 100 + order if raid else order


def sort_rows(rows, mode):
    """BuildRows의 비교(test_member_sort.py sort_rows와 같은 갈래, 붙잡은 차례 없음)."""
    def key(e):
        if mode == "count":
            return (e["count"], e["key"])
        slot = e["slot"] if e["slot"] is not None else e["member_slot"]
        return (0 if e["present"] else 1, slot if slot is not None else math.inf, e["key"])
    return sorted(rows, key=key)


def raid(*members):
    """(키 또는 None, 파티) 목록을 공격대 번호 차례의 roster로 만든다."""
    return [(f"raid{index}", key, group) for index, (key, group) in enumerate(members, start=1)]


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
def test_five_man_numbers():
    roster = [("player", "Arden", None), ("party1", "Bram", None), ("party2", "Cato", None)]
    assert present_keys(roster)[1] == {"Arden": 1, "Bram": 2, "Cato": 3}, "5인: 나 1, 파티1~2가 2~3"


def test_raid_numbers_skip_short_groups():
    roster = raid(("Dara", 2), ("Arden", 1), ("Eli", 2), ("Bram", 1), ("Cato", 1), ("Faye", 8))
    assert present_keys(roster)[1] == {"Arden": 1, "Bram": 2, "Cato": 3, "Dara": 6, "Eli": 7, "Faye": 36}, \
        "1파티 3명은 1~3, 2파티는 6부터, 8파티 첫 자리는 36. 파티 안은 공격대 번호 차례"


def test_unread_name_keeps_its_seat():
    present, numbers = present_keys(raid(("Arden", 1), (None, 1), ("Cato", 1)))
    assert numbers == {"Arden": 1, "Cato": 3}, "이름을 못 읽은 사람도 자리는 센다"
    assert present == {"Arden": 101, "Cato": 103}


def test_unreadable_raid_group_blanks_numbers():
    # 공장이 번호를 보고 템을 넘기므로, 파티 번호를 못 읽으면 그럴듯한 틀린 번호(1~N 차례) 대신 빈칸이다.
    present, numbers = present_keys(raid(("Arden", None), ("Bram", None), ("Cato", None)))
    assert numbers is None and present == {"Arden": 1, "Bram": 2, "Cato": 3}, "모두 못 읽음: 번호 없음, 흐리기는 그대로"
    present, numbers = present_keys(raid(("Arden", 1), ("Bram", None), ("Cato", 1)))
    assert numbers is None and set(present) == {"Arden", "Bram", "Cato"}, "하나만 못 읽어도 번호 없음(겹침 방지)"
    rows = build_rows({"Arden": {"slot": 101}, "Bram": {}}, 0, raid(("Arden", 1), ("Bram", None)))
    assert all(r["number"] is None and r["present"] for r in rows)


def test_no_numbers_outside_the_live_group():
    members = {"Arden": {"slot": 1}, "Bram": {"slot": 2}, "Cato": {"slot": 3}}
    roster = [("player", "Arden", None), ("party1", "Cato", None)]
    rows = {r["key"]: r for r in build_rows(members, 0, roster)}
    assert {k: r["number"] for k, r in rows.items()} == {"Arden": 1, "Bram": None, "Cato": 2}, \
        "나간 사람은 번호가 없고, 남은 사람은 지금 자리"
    assert not rows["Bram"]["present"] and rows["Cato"]["present"], "나간 사람만 흐리다"
    alone = build_rows(members, 0, None)
    assert all(r["number"] is None and r["present"] for r in alone), "그룹이 아니면 번호가 없고 흐리지 않다"
    assert all(r["number"] is None for r in build_rows(members, 2, roster)), "지난 기록은 번호가 없다"
    upcoming = {r["key"]: r for r in build_rows(members, -1, roster)}
    assert {k: r["number"] for k, r in upcoming.items()} == {"Arden": 1, "Bram": None, "Cato": 2}, "다음 판도 지금 그룹 번호"
    assert all(r["present"] and r["slot"] is None for r in upcoming.values()), "다음 판은 예전처럼 아무도 흐리게 하지 않는다"


def test_test_raid_numbers():
    members = {f"M{order:02d}": {"slot": fake_slot(order, True), "absent": order == 17} for order in range(1, 41)}
    numbers = {r["key"]: r["number"] for r in build_rows(members, 0, None, test=True)}
    assert [numbers[f"M{order:02d}"] for order in range(15, 23)] == [15, 16, None, 17, 18, 19, 21, 22], \
        "17번째가 나가면 4파티는 16~19, 5파티는 21부터"
    assert numbers["M40"] == 40 and sorted(n for n in numbers.values() if n) == [n for n in range(1, 41) if n != 20]
    party = {f"M{order}": {"slot": fake_slot(order, False)} for order in range(1, 6)}
    assert sorted(r["number"] for r in build_rows(party, 0, None, test=True)) == [1, 2, 3, 4, 5], "5인 테스트는 1~5"


def test_numbers_follow_people_not_the_sort():
    # 던전 밖에서 공장이 Arden을 2파티로 옮겼다(적어 둔 자리 101은 그대로). Dara는 나갔다.
    members = {"Arden": {"slot": 101, "count": 2}, "Bram": {"slot": 102, "count": 0},
               "Cato": {"slot": 201, "count": 1}, "Dara": {"slot": 5, "count": 0}}
    rows = build_rows(members, 0, raid(("Bram", 1), ("Arden", 2), ("Cato", 2)))
    party = sort_rows(rows, "party")
    assert [r["key"] for r in party] == ["Bram", "Arden", "Cato", "Dara"]
    assert [r["number"] for r in party] == [1, 6, 7, None], "파티 순서면 번호가 커지는 차례"
    by_count = sort_rows(rows, "count")
    assert [r["key"] for r in by_count] == ["Bram", "Dara", "Cato", "Arden"]
    assert {r["key"]: r["number"] for r in by_count} == {"Bram": 1, "Dara": None, "Cato": 7, "Arden": 6}, \
        "득 적은 순이어도 사람마다 번호가 같다"


def test_row_layout():
    text = LUA.read_text(encoding="utf-8")
    name_width = int(re.search(r"^local NAME_WIDTH = (\d+)$", text, re.M).group(1))
    assert re.search(r"^local RESERVE_RIGHT = NAME_WIDTH \+ 8 \+ RESERVE_SIZE$", text, re.M), "선입 아이콘 자리 식이 바뀌었다"
    reserve_x = name_width + 8      # 선입 아이콘 왼쪽 끝: RESERVE_RIGHT - RESERVE_SIZE
    r = ROW
    assert r["NUM_X"] + r["NUM_W"] < r["NAME_X"], "번호 칸 뒤에 이름"
    assert (r["NAME_X"], r["NAME_X"] + r["NAME_W"]) == (22, 4 + name_width), "이름 칸은 전과 같다(22 ~ 4 + NAME_WIDTH)"
    assert r["NAME_X"] + r["NAME_W"] <= reserve_x, "이름은 선입 아이콘 앞에서 끝난다"


def test_lua_writes_seat_numbers_only():
    # 번호는 FillRow와 view.FillCell에서 entry.number로만 쓴다. 12-06의 목록 차례 번호가 돌아오면 안 된다.
    text = LUA.read_text(encoding="utf-8")
    assert text.count('number:SetText(entry.number or "")') == 2
    for old in ("SetText(index + scrollOffset)", "scrollOffset + line)"):
        assert old not in text, old


def test_cell_layout_fits_and_does_not_overlap():
    spans = cell_spans()
    assert spans[0][1] >= 0 and spans[-1][2] <= 188, spans
    assert CELL["NAME_W"] == 68, "이름 폭은 전과 같다"
    for (name_a, _, end_a), (name_b, start_b, _) in zip(spans, spans[1:]):
        assert end_a <= start_b, ("겹침", name_a, name_b, spans)


def test_layout_matches_lua():
    text = LUA.read_text(encoding="utf-8")
    for prefix, table in (("ROW_", ROW), ("CELL_", CELL)):
        for name, value in table.items():
            found = re.search(rf"^\s+{prefix}{name} = (\d+),", text, re.M)
            assert found and int(found.group(1)) == value, (prefix + name, found and found.group(1), value)


if __name__ == "__main__":
    testkit.main(globals())
