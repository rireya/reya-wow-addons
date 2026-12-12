"""본 창 사람 목록 정렬 모의(2026-12-06): addons/LootCount/LootCount.lua의 같은 이름 함수를 같은 갈래로 흉내 낸다.
파티 순서 자리(view.RosterSlot)와 정렬(BuildRows의 비교). 사용자 요청: "정렬 기본을 파티 순서와 맞춰줘"와
"현재처럼 득 수 정렬"도 고를 수 있게. 2026-12-07 머리글 정렬("번호 이름 획득 컬럼 누르면 각 컬럼으로 정렬"):
view.RowBefore(이름 순, 거꾸로), view.NextSort. 설계: docs/LootCount/plans/2026-12-07-header-sort-design.md.
이름은 모두 지어낸 것이다."""
import functools
import math
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402


# --- LootCount.lua와 같은 갈래 ---
def roster_slot(unit, position, subgroup):
    """view.RosterSlot: 5인은 GroupUnits 차례(나, 파티1~4). 공격대는 파티 번호 x 100 + 공격대 번호(공격대 창 차례)."""
    found = re.match(r"^raid(\d+)$", unit)
    if found and isinstance(subgroup, int):
        return subgroup * 100 + int(found.group(1))
    return position


def row_before(a, b, mode, desc):
    """view.RowBefore: "count"는 득 적은 순(desc면 많은 순), "name"은 이름 순(desc면 거꾸로), 그 밖(기본 "party")은
    지금 그룹에 있는 사람 먼저, 그 안은 파티 순서(desc면 거꾸로, 자리를 모르면 늘 뒤). 같으면 이름, 키 순(바로).
    자리(2026-12-07)는 지금 그룹에 있으면 지금 자리(live, PresentKeys), 아니면 적어 둔 자리(slot, UpdateRoster)다."""
    if mode == "count":
        if a["count"] != b["count"]:
            return a["count"] > b["count"] if desc else a["count"] < b["count"]
    elif mode == "name":
        if a["name"] != b["name"]:
            return a["name"] > b["name"] if desc else a["name"] < b["name"]
        return a["key"] < b["key"]
    else:
        present_a, present_b = a["present"] is True, b["present"] is True   # 값이 없으면 없는 사람(nil == false)
        if present_a != present_b:
            return present_a
        slot_a = a["live"] if a["live"] is not None else a["slot"]
        slot_b = b["live"] if b["live"] is not None else b["slot"]
        if slot_a != slot_b:
            if slot_a is None or slot_b is None:
                return slot_a is not None
            return slot_a > slot_b if desc else slot_a < slot_b
    if a["name"] != b["name"]:
        return a["name"] < b["name"]
    return a["key"] < b["key"]


def sort_rows(rows, mode, held=None, desc=False):
    """BuildRows의 비교: 붙잡은 차례(heldOrder)가 먼저, 그다음 view.RowBefore."""
    def compare(a, b):
        if held:
            first, second = held.get(a["key"], math.inf), held.get(b["key"], math.inf)
            if first != second:
                return -1 if first < second else 1
        if row_before(a, b, mode, desc):
            return -1
        return 1 if row_before(b, a, mode, desc) else 0
    return sorted(rows, key=functools.cmp_to_key(compare))


def next_sort(mode, desc, clicked):
    """view.NextSort: 지금 정렬의 머리글을 다시 누르면 방향만 바꾸고, 다른 머리글이면 그 정렬의 바른 방향."""
    if (mode or "party") == clicked:
        return clicked, not desc
    return clicked, False


def row(key, count=0, present=True, slot=None, name=None, live=None):
    return {"key": key, "count": count, "present": present, "slot": slot, "name": name or key, "live": live}


def keys(rows):
    return [r["key"] for r in rows]


# --- 시험 ---
def test_party_order_is_default():
    rows = [row("Jiho", 0, slot=3), row("Arden", 2, slot=1), row("Bram", 1, slot=2)]
    assert keys(sort_rows(rows, None)) == ["Arden", "Bram", "Jiho"], "설정이 없으면 파티 순서"
    assert keys(sort_rows(rows, "party")) == ["Arden", "Bram", "Jiho"]


def test_party_order_puts_leavers_last():
    rows = [row("Cato", slot=1, present=False), row("Dara", slot=4), row("Eli", slot=2)]
    assert keys(sort_rows(rows, "party")) == ["Eli", "Dara", "Cato"], "나간 사람은 지금 있는 사람 뒤"
    rows = [row("Cato", slot=1, present=None), row("Bram", slot=3, present=False), row("Arden", slot=2, present=False)]
    assert keys(sort_rows(rows, "party")) == ["Cato", "Arden", "Bram"], "값이 없어도 나간 사람과 같이 자리 순(코드 검토 뒤)"


def test_party_order_without_slot_falls_back_to_name():
    rows = [row("Mirela"), row("Bram", slot=5), row("Arden")]
    assert keys(sort_rows(rows, "party")) == ["Bram", "Arden", "Mirela"], "자리를 모르는 사람(예전 기록)은 뒤에 이름 순"


def test_party_order_uses_the_live_seat():
    # 던전 밖에서 공장이 Arden을 2파티로 옮겼다: 적어 둔 자리(101)는 그대로지만 지금 자리는 202다.
    rows = [row("Arden", slot=101, live=202), row("Bram", slot=102, live=101), row("Cato", slot=103, present=False)]
    assert keys(sort_rows(rows, "party")) == ["Bram", "Arden", "Cato"], "지금 그룹에 있으면 지금 자리로 정렬한다"


def test_count_order_is_the_old_sort():
    rows = [row("Jiho", 2, slot=1), row("Arden", 0, slot=3), row("Bram", 0, slot=2, present=False)]
    assert keys(sort_rows(rows, "count")) == ["Arden", "Bram", "Jiho"], "득 적은 순, 같으면 이름 순(예전과 같다)"


def test_held_order_wins():
    rows = [row("Arden", slot=1), row("Bram", slot=2)]
    assert keys(sort_rows(rows, "party", {"Bram": 1, "Arden": 2})) == ["Bram", "Arden"], "고치는 중에는 줄을 붙잡는다"


def test_name_order():
    rows = [row("Jiho", 1, slot=1), row("Arden", 0, slot=3), row("Bram", 2, slot=2, present=False)]
    assert keys(sort_rows(rows, "name")) == ["Arden", "Bram", "Jiho"], "이름 순(나간 사람도 섞어서)"
    assert keys(sort_rows(rows, "name", desc=True)) == ["Jiho", "Bram", "Arden"]
    korean = [row("k3", name="하늘"), row("k1", name="가람"), row("k2", name="나무")]
    assert keys(sort_rows(korean, "name")) == ["k1", "k2", "k3"], "가나다 순(UTF-8 바이트 순과 같다)"


def test_reverse_orders():
    rows = [row("Arden", 2, slot=1), row("Bram", 0, slot=3), row("Cato", 2, slot=2), row("Dara", 1, present=False, slot=4),
            row("Eli", 1)]
    assert keys(sort_rows(rows, "party", desc=True)) == ["Bram", "Cato", "Arden", "Eli", "Dara"], \
        "번호 거꾸로: 있는 사람 먼저, 자리를 모르면 그 뒤, 나간 사람은 맨 뒤"
    assert keys(sort_rows(rows, "count", desc=True)) == ["Arden", "Cato", "Dara", "Eli", "Bram"], \
        "득 많은 순, 같으면 이름 순"
    assert keys(sort_rows(rows, "party", {"Eli": 1}, desc=True))[0] == "Eli", "붙잡은 줄이 먼저"


def test_next_sort():
    assert next_sort(None, False, "party") == ("party", True), "기본(번호)에서 번호를 누르면 거꾸로"
    assert next_sort("party", True, "party") == ("party", False)
    assert next_sort("party", True, "count") == ("count", False), "다른 머리글은 바른 방향부터"
    assert next_sort("count", False, "name") == ("name", False)


def test_lua_wiring():
    text = (REPO / "addons" / "LootCount" / "LootCount.lua").read_text(encoding="utf-8")
    assert 'row.number:SetJustifyH("LEFT")' in text and 'cell.number:SetJustifyH("LEFT")' in text, "번호는 왼쪽 맞춤"
    build = text[text.index("local function BuildRows("):text.index("local function PackLines(")]
    assert "return view.RowBefore(a, b, mode, desc)" in build, "BuildRows가 RowBefore로 정렬한다"
    assert build.index("heldOrder") < build.index("view.RowBefore(a, b"), "붙잡은 차례가 먼저"
    assert "a.present == true, b.present == true" in text, "RowBefore가 present 값을 true/false로 맞춘다"
    for label, mode in (("colNumber", "party"), ("colName", "name"), ("colItems", "count"),
                        ("colNumber2", "party"), ("colName2", "name"), ("colItems2", "count")):
        assert f'view.SortButton(header.{label}, "{mode}")' in text, label
    more = text[text.index("function view.OpenMore"):]
    more = more[:more.index("\nend\n")]
    assert "memberSort" not in more and "menuSort" not in text, "… 메뉴에서 정렬을 뺐다"


def test_roster_slot():
    assert roster_slot("player", 1, None) == 1 and roster_slot("party3", 4, None) == 4, "5인: 나, 파티1~4"
    assert roster_slot("raid7", 7, 2) == 207 and roster_slot("raid30", 30, 1) == 130, "공격대: 파티 차례, 그 안은 번호"
    assert roster_slot("raid7", 7, None) == 7, "파티 번호를 못 읽으면 공격대 번호"


def unit_full_name(name, surname):
    """view.UnitFullName: 포에버 UnitName은 성을 두 번째 값(원래 서버 자리)에 준다. "이름 성"으로 잇는다(2026-12-08
    "마우스 올리면 풀 닉네임"). 성이 없으면(비었거나 비밀 값) 이름만."""
    if not isinstance(name, str):
        return None
    if isinstance(surname, str) and surname != "":
        return name + " " + surname
    return name


def test_full_name_from_unit():
    assert unit_full_name("만두", "갈비") == "만두 갈비"
    assert unit_full_name("만두", "") == "만두" and unit_full_name("만두", None) == "만두"
    assert unit_full_name(None, "갈비") is None
    text = (REPO / "addons" / "LootCount" / "LootCount.lua").read_text(encoding="utf-8")
    fn = text[text.index("function view.UnitFullName("):]
    fn = fn[:fn.index("\nend\n")]
    assert "local name, surname = UnitName(unit)" in fn and 'name .. " " .. surname' in fn
    assert "issecretvalue(surname)" in fn, "비밀 값이면 성을 붙이지 않는다"
    roster = text[text.index("local function UpdateRoster("):]
    roster = roster[:roster.index("\nend\n")]
    assert "view.UnitFullName(unit)" in roster, "파티 목록이 성까지 적는다(툴팁의 풀 닉네임)"


if __name__ == "__main__":
    testkit.main(globals())
