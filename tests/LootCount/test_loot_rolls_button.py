# 2026-12-08 "득 장부에서 보는 버튼 추가 해야 할 것 같은데, 마지막 전리품" → 사용자가 "전리품 주사위 창"을 골랐다.
# 본 창 위쪽 [주팟|골팟] 왼쪽에 [전리품] 단추를 두고, 누르면 전리품 주사위 창(GameRolls.lua, 가장 최근 묶음)을
# 열고 닫는다. 기록이 없거나 다음 판이라 [주팟|골팟]이 숨으면 [선입] 왼쪽에 붙는다(빈자리가 없게).
"""Source checks for the main window's [전리품] button."""
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

LUA = (REPO / "addons" / "LootCount" / "LootCount.lua").read_text(encoding="utf-8")


def anchor_of(show_mode):
    """view.UpdateHeader: [전리품]이 붙는 단추. [주팟|골팟]이 보이면 그 왼쪽, 아니면 [선입]([정산]과 같은 자리) 왼쪽."""
    return "modeLoot" if show_mode else "claims"


def test_anchor():
    assert anchor_of(True) == "modeLoot" and anchor_of(False) == "claims"


def test_button_wiring():
    window = LUA[LUA.index("header.modeLoot = NewButton("):LUA.index("for index = 1, MAX_ROWS do")]
    assert "header.lootRolls = NewButton(frame, L.btnLootRolls, 40," in window, "단추(폭 40: 글 32px)"
    assert "ns.ToggleLootRolls()" in window and "L.tipLootRolls" in window, "누르면 전리품 주사위 창을 열고 닫는다"
    update = LUA[LUA.index("function view.UpdateHeader("):]
    update = update[:update.index("\nend\n")]
    assert "header.lootRolls:ClearAllPoints()" in update
    assert 'header.lootRolls:SetPoint("RIGHT", show and header.modeLoot or header.claims, "LEFT", -6, 0)' in update


def test_strings_in_both_languages():
    for needle in ('btnLootRolls = "Loot"', 'btnLootRolls = "전리품"'):
        assert LUA.count(needle) == 1, needle
    assert LUA.count("tipLootRolls = {") == 2, "EN과 KO 툴팁"


if __name__ == "__main__":
    testkit.main(globals())
