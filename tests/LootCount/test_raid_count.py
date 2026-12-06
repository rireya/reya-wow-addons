"""Loot Ledger 공격대 득 세기 모의(2026-12-03): addons/LootCount의 같은 이름 함수를 같은 갈래로 흉내 낸다.
득으로 세는지(Counts), 안 세는 까닭(view.NoCountReason), 배지(view.Badge), 공장 보관이 붙는 때(AddLoot의
held), 부특 표시가 붙는 때(AddLoot의 offspec), 표시를 붙일 기록 고르기(MarkTarget), 거래로 옮길 때
(Trades.lua MoveItems). 설계: docs/LootCount/plans/2026-12-03-raid-support-design.md. 이름은 모두 지어낸 것이다."""
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

ME = "레야"
MIN_QUALITY = 2          # 고급(초록) 이상: 5인과 공격대 등급 설정의 기본
HOLD_GRACE = 15          # 전리품 창이 닫힌 뒤에도 이만큼(초)은 전리품 담당 중으로 본다(MasterLoot.lua)


# --- LootCount.lua와 같은 갈래 (s: 설정, db.offspecCounts / db.raidMinQuality) ---
def counts(item, s):
    """Counts: 선입, 도안, 보관, 빼기는 안 셈. 부특은 설정에 따라. 공격대 템은 등급 설정보다 낮으면 안 셈."""
    if item.get("excluded") or item.get("recipe") or item.get("noCount") or item.get("held"):
        return False
    if item.get("offspec") and s.get("offspecCounts") is not True:
        return False
    if item.get("raid") and (item.get("quality") or MIN_QUALITY) < (s.get("raidMinQuality") or MIN_QUALITY):
        return False
    return True


def no_count_reason(item, s):
    """view.NoCountReason: 득으로 안 세는 까닭(툴팁). 세면 None."""
    if item.get("excluded"):
        return "reserved"
    if item.get("recipe"):
        return "recipe"
    if item.get("held"):
        return "held"
    if item.get("noCount"):
        return "manual"
    if item.get("offspec") and s.get("offspecCounts") is not True:
        return "offspec"
    if item.get("raid") and (item.get("quality") or MIN_QUALITY) < (s.get("raidMinQuality") or MIN_QUALITY):
        return "grade"
    return None


def badge(item, greed_like):
    """view.Badge: 템 아이콘 배지 하나. 선 > 도 > 보 > 빼 > 부 > 차(차비는 격자에서 게임 주사위 기록이 있을 때)."""
    for flag, text in (("excluded", "선"), ("recipe", "도"), ("held", "보"), ("noCount", "빼"), ("offspec", "부")):
        if item.get(flag):
            return text
    return "차" if greed_like else ""


# --- MasterLoot.lua ---
def master_looting(open_, closed_at, now, slot_ids, id_):
    """ns.MasterLooting(id): 그 템이 전리품 담당자 창에서 나눌 칸(받을 사람이 있는 칸)이던 템이고, 그 창이 열려
    있거나 닫힌 지 HOLD_GRACE초 안. 검토 뒤(2026-12-03) 나눌 칸이던 템만 본다(등급 아래 자동 획득은 빼려고)."""
    if id_ not in slot_ids:
        return False
    return open_ or (closed_at is not None and now - closed_at <= HOLD_GRACE)


# --- LootCount.lua AddLoot ---
def hold_on_loot(kind, mine, hold_setting, looting, won_round):
    """공장 보관: 공격대 기록, 내가 받음, 보관 설정(기본 켜짐), 전리품 담당 중, 그 템 판에서 내가 이긴 게 아님."""
    return kind == "raid" and mine and hold_setting is not False and looting and not won_round


def offspec_on_loot(receiver, me, round_info):
    """지금 판(round_info: 이 템의 판이면 {kind, winner})이 부특 판이고, 남에게 줬거나 내가 이겨서 받은 템."""
    if not round_info or round_info["kind"] != "off":
        return False
    return receiver != me or round_info.get("winner") == receiver


def mark_target(items, item_id, me):
    """MarkTarget: 부특 표시를 붙일 기록. 내 몫, 같은 아이디, 판 기록(sale) 없음. 보관을 먼저, 오래된 것부터."""
    mine = [it for it in items if it["id"] == item_id and it["owner"] == me and not it.get("sale")]
    held = [it for it in mine if it.get("held")]
    pool = held or mine
    return pool[0] if pool else None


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
    받은 템(who → by): 오래된 것. 판 기록을 지우고, 공격대 기록에서 나눌 템(wasHeld)이었으면 다시 보관한다."""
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
    """보관으로 표시: 내 템만(나눌 템이라고 손으로 정할 때)."""
    if it["owner"] != me:
        return False
    it["held"] = it["wasHeld"] = True
    return True


def item(id_, owner=ME, **flags):
    return {"id": id_, "owner": owner, "quality": flags.pop("quality", 4), **flags}


# --- 시험 ---
def test_counts_plain_and_old_flags():
    s = {}
    assert counts(item(1), s), "아무 표시 없으면 1득"
    assert not counts(item(1, excluded=True), s), "선입"
    assert not counts(item(1, recipe=True), s), "도안"


def test_counts_new_flags():
    s = {}
    assert not counts(item(1, held=True), s), "공장 보관"
    assert not counts(item(1, noCount=True), s), "득에서 빼기"
    assert not counts(item(1, offspec=True), s), "부특: 기본은 안 셈"
    assert counts(item(1, offspec=True), {"offspecCounts": True}), "부특도 1득 설정"
    assert not counts(item(1, offspec=True), {"offspecCounts": False})


def test_counts_raid_grade():
    blue = item(1, raid=True, quality=3)
    assert counts(blue, {}), "기본 등급(고급)이면 파랑도 1득"
    assert counts(blue, {"raidMinQuality": 3})
    assert not counts(blue, {"raidMinQuality": 4}), "보라부터 세면 파랑은 안 셈"
    assert counts(item(1, quality=3), {"raidMinQuality": 4}), "5인 기록 템(raid 없음)에는 등급을 안 본다"
    assert counts(item(1, raid=True, quality=None), {"raidMinQuality": 4}) is False, "등급을 모르면 고급으로 본다"


def test_reason_matches_counts():
    settings = [{}, {"offspecCounts": True}, {"raidMinQuality": 4}]
    flags = ["excluded", "recipe", "held", "noCount", "offspec"]
    for s in settings:
        for mask in range(1 << len(flags)):
            for raid, quality in ((None, 4), (True, 3)):
                it = item(1, raid=raid, quality=quality, **{f: True for i, f in enumerate(flags) if mask >> i & 1})
                assert counts(it, s) == (no_count_reason(it, s) is None), (it, s)


def test_reason_order():
    s = {"raidMinQuality": 4}
    assert no_count_reason(item(1, excluded=True, held=True), s) == "reserved"
    assert no_count_reason(item(1, recipe=True, noCount=True), s) == "recipe"
    assert no_count_reason(item(1, held=True, noCount=True, offspec=True), s) == "held"
    assert no_count_reason(item(1, noCount=True, offspec=True), s) == "manual"
    assert no_count_reason(item(1, offspec=True, raid=True, quality=3), s) == "offspec"
    assert no_count_reason(item(1, raid=True, quality=3), s) == "grade"
    assert no_count_reason(item(1), s) is None


def test_badge_order():
    assert badge(item(1, excluded=True, recipe=True), True) == "선"
    assert badge(item(1, recipe=True, held=True), True) == "도"
    assert badge(item(1, held=True, noCount=True), True) == "보"
    assert badge(item(1, noCount=True, offspec=True), True) == "빼"
    assert badge(item(1, offspec=True), True) == "부", "부특은 세는 설정이어도 표시한다"
    assert badge(item(1), True) == "차" and badge(item(1), False) == ""


def test_master_looting_window_and_grace():
    slots = {7}
    assert master_looting(True, None, 100, slots, 7), "전리품 창이 열려 있다"
    assert master_looting(False, 90, 100, slots, 7), "닫힌 뒤 15초 안"
    assert not master_looting(False, 80, 100, slots, 7), "닫힌 뒤 20초"
    assert not master_looting(False, None, 100, set(), 7), "전리품 담당자로 창을 본 적 없음"


def test_master_looting_only_slot_items():
    assert not master_looting(True, None, 100, {7}, 9), "나눌 칸이 아니던 템(등급 아래 자동 획득 등)은 보관 안 함"


def test_hold_on_loot():
    assert hold_on_loot("raid", True, None, True, False), "공격대, 내가 받음, 기본 설정(켜짐), 전리품 담당 중"
    assert not hold_on_loot("party", True, None, True, False), "5인 기록은 보관 없음"
    assert not hold_on_loot("raid", False, None, True, False), "남이 받은 템"
    assert not hold_on_loot("raid", True, False, True, False), "보관 설정을 끔"
    assert not hold_on_loot("raid", True, None, False, False), "전리품 담당이 아님(그룹 루팅 등)"
    assert not hold_on_loot("raid", True, None, True, True), "그 템 판에서 내가 이겨서 받음"


def test_offspec_on_loot():
    off = {"kind": "off", "winner": "Jiho"}
    assert offspec_on_loot("Jiho", ME, off), "부특 판 승자에게 시체에서 바로 줌"
    assert offspec_on_loot("Bram", ME, off), "판 승자와 달라도 남에게 준 템이면 부특 판의 템이다"
    assert not offspec_on_loot("Jiho", ME, {"kind": "main", "winner": "Jiho"})
    assert not offspec_on_loot("Jiho", ME, None), "지금 판이 이 템의 판이 아님"
    assert not offspec_on_loot(ME, ME, {"kind": "off", "winner": None}), "공장이 먼저 먹는 템(아직 승자 없음)"
    assert offspec_on_loot(ME, ME, {"kind": "off", "winner": ME}), "부특 판에서 내가 이겨서 받음"


def test_mark_target():
    items = [item(7, "Jiho"), item(7), item(7, held=True), item(8, held=True), item(7, held=True)]
    assert mark_target(items, 7, ME) is items[2], "보관인 내 템 가운데 오래된 것"
    items[2]["held"] = None
    items[4]["held"] = None
    assert mark_target(items, 7, ME) is items[1], "보관이 없으면 내 템 가운데 오래된 것"
    items[1]["sale"] = {"who": "Bram"}
    assert mark_target(items, 7, ME) is items[2], "판 기록이 있는 템은 뺀다"
    assert mark_target(items, 9, ME) is None


def test_move_clears_held():
    items = [item(7, held=True, offspec=True), item(7, held=True)]
    moved = move_items(items, [7], ME, "Jiho")
    assert moved == 1 and items[0]["owner"] == "Jiho", items
    assert items[0].get("held") is None and items[0].get("offspec") is True, "보관은 지우고 부특 표시는 따라간다"
    assert counts(items[0], {"offspecCounts": True}) and not counts(items[0], {}), items[0]
    assert items[1]["owner"] == ME and items[1]["held"] is True, "한 칸에 하나만, 보관인 것 가운데 오래된 것부터"


def test_move_prefers_held_copy():
    won, held = item(7), item(7, held=True, wasHeld=True)
    items = [won, held]
    move_items(items, [7], ME, "Jiho")
    assert held["owner"] == "Jiho" and won["owner"] == ME, "내가 이긴 같은 템이 아니라 나눌 템(보관)을 넘긴다"
    assert counts(won, {}) and counts(held, {}), "내 1득과 받은 사람 1득"


def test_traded_back_is_held_again():
    it = item(7, held=True, wasHeld=True)
    items = [it]
    move_items(items, [7], ME, "Jiho")
    move_items(items, [], ME, "Jiho", got_ids=[7], raid=True)
    assert it["owner"] == ME and it["held"] is True, "나눌 템을 돌려받으면 다시 보관"


def test_got_from_looter_counts():
    it = item(7, "Jiho")
    items = [it]
    move_items(items, [], ME, "Jiho", got_ids=[7], raid=True)
    assert it["owner"] == ME and it.get("held") is None and counts(it, {}), "다른 공장이 넘겨 준 내 템은 1득"


def test_move_matches_reserve():
    claims = [{"id": 7, "owner": "Jiho", "done": None}]
    it = item(7, held=True, wasHeld=True)
    move_items([it], [7], ME, "Jiho", claims=claims)
    assert it.get("excluded") and claims[0]["done"], "받은 사람의 선입이면 선입으로 맞춘다"
    assert not counts(it, {})


def test_move_menu_clears_held():
    claims = [{"id": 7, "owner": "Bram", "done": None}]
    it = item(7, held=True, wasHeld=True)
    move_to(it, "Bram", claims)
    assert it["owner"] == "Bram" and it.get("held") is None and it.get("excluded"), it


def test_manual_hold_only_my_items():
    mine, other = item(7), item(8, "Jiho")
    assert hold_mark(mine, ME) and mine["held"] and mine["wasHeld"]
    assert not hold_mark(other, ME) and not other.get("held"), "남의 템은 보관으로 표시하지 않는다"


if __name__ == "__main__":
    testkit.main(globals())
