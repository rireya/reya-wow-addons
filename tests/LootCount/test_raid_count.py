"""Loot Ledger 공격대 득 세기 모의(2026-12-03): addons/LootCount의 같은 이름 함수를 같은 갈래로 흉내 낸다.
전리품 담당자 판단(ns.MasterLooting), 거래로 옮길 때(Trades.lua MoveItems), 템 메뉴의 옮기기와 보관.
설계: docs/LootCount/plans/2026-12-03-raid-support-design.md. 2026-12-06 부른 대로 셈부터 득 세기(Counts),
까닭, 배지, 기록에 붙는 표시, MarkTarget은 test_count_by_call.py가 흉내 낸다. 이름은 모두 지어낸 것이다."""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))
import testkit  # noqa: E402
import test_count_by_call as calls  # noqa: E402

ME = calls.ME
HOLD_GRACE = 15          # 전리품 창이 닫힌 뒤에도 이만큼(초)은 전리품 담당 중으로 본다(MasterLoot.lua)
counts = calls.counts
item = calls.item


# --- MasterLoot.lua ---
def master_looting(open_, closed_at, now, slot_ids, id_):
    """ns.MasterLooting(id): 그 템이 전리품 담당자 창에서 나눌 칸(받을 사람이 있는 칸)이던 템이고, 그 창이 열려
    있거나 닫힌 지 HOLD_GRACE초 안. 검토 뒤(2026-12-03) 나눌 칸이던 템만 본다(등급 아래 자동 획득은 빼려고)."""
    if id_ not in slot_ids:
        return False
    return open_ or (closed_at is not None and now - closed_at <= HOLD_GRACE)


# --- LootCount.lua MatchClaim: 그 템의 주인이 선입한 템이면 선입으로 맞춘다 ---
def match_claim(it, claims):
    for claim in claims or []:
        if claim["id"] == it["id"] and not claim.get("done") and claim["owner"] == it["owner"]:
            claim["done"] = True
            it["excluded"] = it["claimed"] = True
            return True
    return False


# --- Trades.lua MoveItems ---
def move_items(items, gave_ids, by, who, got_ids=(), raid=False, hold=True, claims=None):
    """준 템(by → who): 보관인 기록을 먼저(검토 뒤), 없으면 오래된 것. 보관을 지우고 받은 사람 선입과 맞춘다.
    받은 템(who → by): 오래된 것. 판 기록을 지우고, 공격대 기록에서 나눌 템(wasHeld)이었으면 다시 보관한다.
    부른 판(call), 나눈 템(dist), 손으로 정한 값(manual)은 기록에 남아 함께 옮겨 간다."""
    moved = 0

    def pick(id_, owner, prefer_held):
        first = None
        for it in items:
            if it["id"] == id_ and it["owner"] == owner:
                if not prefer_held or it.get("held"):
                    return it
                first = first or it
        return first

    for id_ in gave_ids:
        it = pick(id_, by, True)
        if it:
            it["owner"], it["held"] = who, None
            match_claim(it, claims)
            moved += 1
    for id_ in got_ids:
        it = pick(id_, who, False)
        if it:
            it["owner"], it["sale"] = by, None
            it["held"] = True if (raid and hold is not False and it.get("wasHeld")) else None
            moved += 1
    return moved


# --- LootCount.lua 템 메뉴 ---
def move_to(it, who, claims):
    """다른 사람에게 옮기기: 보관을 지우고 받은 사람 선입과 맞춘다(거래로 옮길 때와 같다)."""
    it["owner"], it["held"] = who, None
    match_claim(it, claims)


def hold_mark(it, me):
    """나눌 템으로 보관: 내 템만. 공격대 기록이면 내가 나눈 템(dist)으로도 친다(2026-12-06, 전리품 창을 못 읽어
    보관이 빠진 템을 바로잡는 길)."""
    if it["owner"] != me:
        return False
    it["held"] = it["wasHeld"] = True
    if it.get("raid") and not it.get("dist"):
        it["dist"] = it["handDist"] = True
    return True


def unhold_mark(it):
    """보관 풀기(내 몫으로 둠): 보관만 푼다. 손으로 보관하며 붙인 dist(handDist)는 함께 뗀다(코드 검토 뒤
    2026-12-06: 잘못 눌러 보관했다 풀어도 득이 그대로 돌아오게). 전리품 창이 붙인 dist는 그대로 둔다."""
    it["held"] = None
    if it.get("handDist"):
        it["dist"] = it["handDist"] = None


def boss_item(id_, owner=ME, **flags):
    """공장이 주특으로 부른 보스 템(공격대 기록, 내가 나눈 템)."""
    return item(id_, owner, raid=True, dist=True, call=flags.pop("call", "main"), **flags)


# --- 시험 ---
def test_master_looting_window_and_grace():
    slots = {7}
    assert master_looting(True, None, 100, slots, 7), "전리품 창이 열려 있다"
    assert master_looting(False, 90, 100, slots, 7), "닫힌 뒤 15초 안"
    assert not master_looting(False, 80, 100, slots, 7), "닫힌 뒤 20초"
    assert not master_looting(False, None, 100, set(), 7), "전리품 담당자로 창을 본 적 없음"


def test_master_looting_only_slot_items():
    assert not master_looting(True, None, 100, {7}, 9), "나눌 칸이 아니던 템(등급 아래 자동 획득 등)은 보관 안 함"


def test_move_clears_held_and_keeps_call():
    items = [boss_item(7, held=True, call="off"), boss_item(7, held=True)]
    moved = move_items(items, [7], ME, "Jiho")
    assert moved == 1 and items[0]["owner"] == "Jiho", items
    assert items[0].get("held") is None and items[0]["call"] == "off", "보관은 지우고 부른 판은 따라간다"
    assert counts(items[0], {"offspecCounts": True}) and not counts(items[0], {}), items[0]
    assert items[1]["owner"] == ME and items[1]["held"] is True, "한 칸에 하나만, 보관인 것 가운데 오래된 것부터"


def test_move_keeps_hand_out_value():
    it = boss_item(7, held=True, wasHeld=True, manual=False)
    move_items([it], [7], ME, "Jiho")
    assert it["owner"] == "Jiho" and not counts(it, {}), "보관 템에 정해 둔 0득은 넘긴 뒤에 쓴다"
    uncalled = boss_item(8, held=True, wasHeld=True, call=None)
    move_items([uncalled], [8], ME, "Bram")
    assert uncalled["owner"] == "Bram" and not counts(uncalled, {}), "부른 판 없이 넘긴 템(인원수 주사위)은 0득"


def test_move_prefers_held_copy():
    won, held = boss_item(7), boss_item(7, held=True, wasHeld=True)
    items = [won, held]
    move_items(items, [7], ME, "Jiho")
    assert held["owner"] == "Jiho" and won["owner"] == ME, "내가 이긴 같은 템이 아니라 나눌 템(보관)을 넘긴다"
    assert counts(won, {}) and counts(held, {}), "내 1득과 받은 사람 1득"


def test_traded_back_is_held_again():
    it = boss_item(7, held=True, wasHeld=True)
    items = [it]
    move_items(items, [7], ME, "Jiho")
    move_items(items, [], ME, "Jiho", got_ids=[7], raid=True)
    assert it["owner"] == ME and it["held"] is True, "나눌 템을 돌려받으면 다시 보관"


def test_got_from_looter_counts():
    it = item(7, "Jiho", raid=True)
    items = [it]
    move_items(items, [], ME, "Jiho", got_ids=[7], raid=True)
    assert it["owner"] == ME and it.get("held") is None and counts(it, {}), "다른 공장이 넘겨 준 내 템은 등급대로"


def test_move_matches_reserve():
    claims = [{"id": 7, "owner": "Jiho", "done": None}]
    it = boss_item(7, held=True, wasHeld=True)
    move_items([it], [7], ME, "Jiho", claims=claims)
    assert it.get("excluded") and claims[0]["done"], "받은 사람의 선입이면 선입으로 맞춘다"
    assert not counts(it, {})


def test_move_menu_clears_held():
    claims = [{"id": 7, "owner": "Bram", "done": None}]
    it = boss_item(7, held=True, wasHeld=True)
    move_to(it, "Bram", claims)
    assert it["owner"] == "Bram" and it.get("held") is None and it.get("excluded"), it


def test_manual_hold_only_my_items():
    mine, other = item(7), item(8, "Jiho")
    assert hold_mark(mine, ME) and mine["held"] and mine["wasHeld"] and not mine.get("dist"), "5인 기록은 보관만"
    assert not hold_mark(other, ME) and not other.get("held"), "남의 템은 보관으로 표시하지 않는다"


def test_manual_hold_marks_raid_items_dist():
    it = item(7, raid=True, quality=3)
    assert counts(it, {}), "전리품 창을 못 읽어 보관이 빠진 템: 공대원 템처럼 등급대로 1득"
    hold_mark(it, ME)
    assert it["dist"] and not counts(it, {}) and not calls.counts_unheld(it, {}), "나눌 템이 되어 부른 판대로"


def test_unhold_undoes_manual_hold():
    it = item(7, raid=True, quality=3)
    hold_mark(it, ME)
    unhold_mark(it)
    assert not it.get("held") and not it.get("dist") and counts(it, {}), \
        "잘못 눌러 보관했다 풀면 등급대로 1득으로 돌아온다(코드 검토 뒤)"
    looted = boss_item(8, held=True, call=None)
    unhold_mark(looted)
    assert looted["dist"] and not looted.get("held"), "전리품 창이 붙인 dist는 풀어도 남는다"


if __name__ == "__main__":
    testkit.main(globals())
