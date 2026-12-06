"""본 창 사람 목록 정렬 모의(2026-12-06): addons/LootCount/LootCount.lua의 같은 이름 함수를 같은 갈래로 흉내 낸다.
파티 순서 자리(view.RosterSlot)와 정렬(BuildRows의 비교). 사용자 요청: "정렬 기본을 파티 순서와 맞춰줘"와
"현재처럼 득 수 정렬"도 고를 수 있게. 이름은 모두 지어낸 것이다."""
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


def sort_rows(rows, mode, held=None):
    """BuildRows의 비교: 붙잡은 차례(heldOrder)가 먼저. mode "count"는 득 적은 순(예전), 그 밖(기본 "party")은
    지금 그룹에 있는 사람 먼저, 그 안은 파티 순서(자리를 모르면 뒤). 같으면 이름, 키 순."""
    def key(e):
        parts = []
        if held:
            parts.append(held.get(e["key"], math.inf))
        if mode == "count":
            parts.append(e["count"])
        else:
            parts.append(0 if e["present"] else 1)
            parts.append(e["slot"] if e["slot"] is not None else math.inf)
        parts += [e["name"], e["key"]]
        return tuple(parts)
    return sorted(rows, key=key)


def row(key, count=0, present=True, slot=None, name=None):
    return {"key": key, "count": count, "present": present, "slot": slot, "name": name or key}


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


def test_party_order_without_slot_falls_back_to_name():
    rows = [row("Mirela"), row("Bram", slot=5), row("Arden")]
    assert keys(sort_rows(rows, "party")) == ["Bram", "Arden", "Mirela"], "자리를 모르는 사람(예전 기록)은 뒤에 이름 순"


def test_count_order_is_the_old_sort():
    rows = [row("Jiho", 2, slot=1), row("Arden", 0, slot=3), row("Bram", 0, slot=2, present=False)]
    assert keys(sort_rows(rows, "count")) == ["Arden", "Bram", "Jiho"], "득 적은 순, 같으면 이름 순(예전과 같다)"


def test_held_order_wins():
    rows = [row("Arden", slot=1), row("Bram", slot=2)]
    assert keys(sort_rows(rows, "party", {"Bram": 1, "Arden": 2})) == ["Bram", "Arden"], "고치는 중에는 줄을 붙잡는다"


def test_roster_slot():
    assert roster_slot("player", 1, None) == 1 and roster_slot("party3", 4, None) == 4, "5인: 나, 파티1~4"
    assert roster_slot("raid7", 7, 2) == 207 and roster_slot("raid30", 30, 1) == 130, "공격대: 파티 차례, 그 안은 번호"
    assert roster_slot("raid7", 7, None) == 7, "파티 번호를 못 읽으면 공격대 번호"


if __name__ == "__main__":
    testkit.main(globals())
