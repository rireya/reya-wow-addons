"""Loot Ledger 부른 대로 셈 모의(2026-12-06): addons/LootCount/LootCount.lua의 같은 이름 함수를 같은 갈래로
흉내 낸다. 부른 판(view.CallOf), 자동 셈(view.AutoCounts), 손으로 정한 값과 보관(view.CountsUnheld, Counts),
안 세는 까닭(view.NoCountReason), 배지(view.Mark), 템 클릭(view.ToggleCount), 부르기(view.SetCall), 선입 붙이기
(ToggleExcluded), 기록할 템(view.Recordable), 기록에 붙는 표시(AddLoot), 표시를 붙일 내 기록(view.MarkTarget,
ns.MarkCall). 설계: docs/LootCount/plans/2026-12-06-count-by-call-design.md. 이름은 모두 지어낸 것이다."""
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

ME = "레야"
MIN_QUALITY = 2          # 고급(초록) 이상: 5인과 공격대 등급 설정의 기본
BOP, BOE = 1, 2          # 귀속 종류(획득 시, 착용 시)
CLASS_QUEST = 12
ON = {"offspecCounts": True}


def item(id_, owner=ME, **flags):
    return {"id": id_, "owner": owner, "quality": flags.pop("quality", 4), **flags}


# --- LootCount.lua와 같은 갈래 (s: 설정, db.offspecCounts / db.raidMinQuality) ---
def call_of(it):
    """view.CallOf: 그 템을 마지막으로 부른 판. 예전 기록의 부특 표시(offspec)는 "off"로 읽는다."""
    return it.get("call") or ("off" if it.get("offspec") else None)


def below_grade(it, s):
    return bool(it.get("raid")) and (it.get("quality") or MIN_QUALITY) < (s.get("raidMinQuality") or MIN_QUALITY)


def auto_counts(it, s):
    """view.AutoCounts: 손으로 정한 값과 보관을 빼고 정하는 셈. 예전 빼기, 선입, 도안은 0득.
    내가 나눈 템(dist)은 주특 판만 1득(부특은 설정), 그 밖의 템은 전원 판 0득, 부특은 설정, 공격대 등급.
    주사위로 이긴 착귀(boe, 2026-12-08 "득 포함은 안시키지만 표기는")도 0득이다."""
    if it.get("noCount") or it.get("excluded") or it.get("recipe") or it.get("boe"):
        return False
    call = call_of(it)
    off_counts = s.get("offspecCounts") is True
    if it.get("dist"):
        if call == "main":
            return True
        return call == "off" and off_counts
    if call == "all" or (call == "off" and not off_counts):
        return False
    return not below_grade(it, s)


def counts_unheld(it, s):
    """view.CountsUnheld: 보관을 뺀 셈. 손으로 정한 값(manual)이 있으면 그 값. 보관 템이면 넘긴 뒤의 값이다."""
    manual = it.get("manual")
    return manual if manual is not None else auto_counts(it, s)


def counts(it, s):
    """Counts: 보관이면 0득, 아니면 손으로 정한 값, 그다음 자동."""
    return False if it.get("held") else counts_unheld(it, s)


def no_count_reason(it, s):
    """view.NoCountReason: 득으로 안 세는 까닭(툴팁). Counts와 같은 차례이고, 세면 None."""
    if it.get("held"):
        return "held"
    manual = it.get("manual")
    if manual is not None:
        return None if manual else "manual"
    if it.get("noCount"):
        return "manual"
    if it.get("excluded"):
        return "reserved"
    if it.get("recipe"):
        return "recipe"
    if it.get("boe"):
        return "boe"
    call = call_of(it)
    off_counts = s.get("offspecCounts") is True
    if it.get("dist"):
        if call == "main":
            return None
        if call == "off":
            return None if off_counts else "offspec"
        return "all" if call == "all" else "uncalled"
    if call == "all":
        return "all"
    if call == "off" and not off_counts:
        return "offspec"
    if below_grade(it, s):
        return "grade"
    return None


def badge(it, greed_like):
    """view.Mark + view.Badge: 손으로 정한 템은 보관이면 "보", 0득이면 "빼", 1득이면 없음(차비는 보인다).
    그 밖에는 선 > 도 > 착 > 보 > 빼 > 부(부른 부특 판). 전원 판과 부른 판이 없는 템은 배지 없이 흐리다."""
    manual = it.get("manual")
    for flag, text in (("excluded", "선"), ("recipe", "도"), ("boe", "착"), ("held", "보"), ("noCount", "빼"),
                       ("offspec", "부")):
        if manual is not None:
            on = (flag == "held" and it.get("held")) or (flag == "noCount" and manual is False)
        elif flag == "offspec":
            on = call_of(it) == "off"
        else:
            on = it.get(flag)
        if on:
            return text
    return "차" if greed_like else ""


def toggle_count(it, s):
    """view.ToggleCount: 템 클릭. 지금 값(보관 템은 넘길 값)을 뒤집는다. 예전 빼기는 지우고, 뒤집은 값이 자동과
    같으면 손으로 정한 값도 지운다. 뒤집은 값을 돌려준다."""
    want = not counts_unheld(it, s)
    it["noCount"] = None
    it["manual"] = None if want == auto_counts(it, s) else want
    return want


def set_call(it, kind):
    """view.SetCall: 부른 판을 붙인다. 마지막에 한 것이 이기므로 손으로 정한 값, 예전 빼기와 부특 표시를 지운다."""
    it["call"] = kind
    it["manual"] = it["noCount"] = it["offspec"] = None


def toggle_reserve(it):
    """ToggleExcluded(템 메뉴의 선입 표시·해제): 손으로 정한 값을 지운다(마지막에 한 것이 이긴다)."""
    it["excluded"] = None if it.get("excluded") else True
    it["manual"] = None


def recordable(bind, quality, class_id, raid_looting):
    """view.Recordable: 고급 이상이고 퀘스트 템이 아닌 획귀. 공격대 기록에서 내가 전리품 담당자로 나눈 착귀도."""
    if not quality or quality < MIN_QUALITY or class_id == CLASS_QUEST:
        return False
    return bind == BOP or (bind == BOE and raid_looting)


BOE_MIN_QUALITY = 3      # 희귀(파랑) 이상


def rolled_boe(bind, quality, class_id, via):
    """view.RolledBoe(2026-12-08): 득 장부에 표시만 하는 착귀. 주사위로 이긴(won) 희귀 이상 착귀이고 퀘스트 템이
    아니다. recordable이 아닐 때만 쓴다(공장이 나눈 착귀는 예전처럼 부른 대로 센다)."""
    return bind == BOE and via == "won" and quality is not None and quality >= BOE_MIN_QUALITY \
        and class_id != CLASS_QUEST


def loot_flags(kind, receiver, me, hold_setting, looting, round_info):
    """AddLoot가 새 기록에 붙이는 표시. looting은 ns.MasterLooting(id)(받은 사람과 상관없이 본다).
    round_info는 지금 판이 이 템의 판이면 {kind, winner, explicit}(ns.RoundFor)."""
    flags = {}
    mine = receiver == me
    won = round_info is not None and round_info.get("winner") == receiver
    if kind == "raid":
        flags["raid"] = True
        flags["dist"] = True if looting else None
        flags["held"] = True if (mine and hold_setting is not False and looting and not won) else None
        flags["wasHeld"] = flags["held"]
    if round_info and round_info.get("explicit"):
        flags["call"] = round_info["kind"]
    return flags


def mark_target(items, item_id, me, held_only=False):
    """view.MarkTarget: 표시를 붙일 내 기록. 내 몫, 같은 아이디, 판 기록(sale) 없음. 보관을 먼저(오래된 것부터),
    보관 가운데 아직 부른 판이 없는 템을 먼저(두 번째 코드 검토 뒤: 같은 템 둘을 차례로 부를 때). 보관이 없으면 아직
    부른 판이 없는 템 가운데 새것(코드 검토 뒤 2026-12-06: 부른 대로 센 지난 템을 고쳐 쓰지 않게).
    held_only(heldOnly, ns.ResolveHeld)면 보관 템만 본다."""
    mine = [it for it in items if it["id"] == item_id and it["owner"] == me and not it.get("sale")]
    held = [it for it in mine if it.get("held")]
    if held:
        uncalled = [it for it in held if call_of(it) is None]
        return (uncalled or held)[0]
    if held_only:
        return None
    fresh = [it for it in mine if call_of(it) is None]
    return fresh[-1] if fresh else None


def mark_call(items, item_id, me, kind):
    """ns.MarkCall: 채팅으로 부른 판. 그 템의 내 기록(MarkTarget)에 부른 판을 붙이고 그 기록을 돌려준다."""
    target = mark_target(items, item_id, me)
    if target is not None:
        set_call(target, kind)
    return target


# --- 시험 ---
def test_call_of_reads_old_offspec():
    assert call_of(item(1)) is None
    assert call_of(item(1, call="all")) == "all"
    assert call_of(item(1, offspec=True)) == "off", "예전 부특 표시는 부특 판으로 읽는다"
    assert call_of(item(1, call="main", offspec=True)) == "main", "부른 판이 있으면 그것을 따른다"


def test_dist_counts_only_main_calls():
    s = {}
    assert counts(item(1, raid=True, dist=True, call="main"), s), "주특으로 부르고 넘긴 템은 1득"
    assert not counts(item(1, raid=True, dist=True), s), "부른 판 없이 넘긴 템(인원수 주사위)은 0득"
    assert not counts(item(1, raid=True, dist=True, call="all"), s), "전원 판은 0득"
    assert not counts(item(1, raid=True, dist=True, call="off"), s), "부특 판: 기본은 0득"
    assert counts(item(1, raid=True, dist=True, call="off"), ON), "부특도 1득 설정"
    assert counts(item(1, raid=True, dist=True, call="main", quality=2), {"raidMinQuality": 4}), \
        "내가 나눈 템에는 등급 설정을 쓰지 않는다"


def test_other_items_keep_grade_rule():
    s = {"raidMinQuality": 3}
    assert counts(item(1, raid=True, quality=3), s), "공대원 기록: 등급 이상은 1득"
    assert not counts(item(1, raid=True, quality=2), s), "등급 아래는 0득"
    assert counts(item(1, quality=2), s), "5인 기록에는 등급을 안 본다"
    assert not counts(item(1, call="all"), s), "전원 판은 어디서나 0득"
    assert not counts(item(1, call="off"), {}) and counts(item(1, call="off"), ON)
    assert counts(item(1, call="main"), s)
    assert not counts(item(1, raid=True, quality=2, call="main"), s), "공대원 기록은 주특 판이어도 등급을 본다"
    assert not counts(item(1, raid=True, quality=None), {"raidMinQuality": 4}), "등급을 모르면 고급으로 본다"


def test_reserve_recipe_and_old_manual():
    s = {}
    for flags in ({"excluded": True}, {"recipe": True}, {"noCount": True}):
        assert not counts(item(1, raid=True, dist=True, call="main", **flags), s), flags
        assert not counts(item(1, **flags), s), flags


def test_held_then_manual_then_auto():
    s = {}
    assert not counts(item(1, held=True, manual=True), s), "보관이면 손으로 정한 값과 상관없이 0득"
    assert counts_unheld(item(1, held=True, manual=True), s), "손으로 정한 값은 넘긴 뒤에 쓴다"
    assert counts(item(1, raid=True, dist=True, manual=True), s), "손으로 1득"
    assert not counts(item(1, call="main", manual=False), s), "손으로 0득"
    assert counts(item(1, excluded=True, manual=True), s), "손으로 정한 값이 선입보다 먼저"
    assert counts(item(1, noCount=True, manual=True), s), "손으로 정한 값이 예전 빼기보다 먼저"
    assert counts_unheld(item(1, held=True, raid=True, dist=True, call="main"), s), "보관 템의 넘길 값은 부른 대로"


def test_reason_matches_counts():
    flags = ["excluded", "recipe", "held", "noCount", "dist"]
    for s in ({}, ON, {"raidMinQuality": 4}):
        for mask in range(1 << len(flags)):
            on = {f: True for i, f in enumerate(flags) if mask >> i & 1}
            for call in (None, "main", "off", "all"):
                for manual in (None, True, False):
                    for offspec in (None, True):
                        for raid, quality in ((None, 4), (True, 3)):
                            it = item(1, raid=raid, quality=quality, call=call, manual=manual, offspec=offspec, **on)
                            assert counts(it, s) == (no_count_reason(it, s) is None), (it, s)


def test_reason_order():
    s = {"raidMinQuality": 4}
    assert no_count_reason(item(1, held=True, excluded=True, manual=True), s) == "held", "보관이 맨 먼저"
    assert no_count_reason(item(1, manual=False, call="main", dist=True), s) == "manual"
    assert no_count_reason(item(1, manual=True, excluded=True), s) is None
    assert no_count_reason(item(1, noCount=True, excluded=True), s) == "manual"
    assert no_count_reason(item(1, excluded=True, recipe=True), s) == "reserved"
    assert no_count_reason(item(1, recipe=True, dist=True), s) == "recipe"
    assert no_count_reason(item(1, dist=True, call="off"), s) == "offspec"
    assert no_count_reason(item(1, dist=True, offspec=True), s) == "offspec", "예전 부특 표시"
    assert no_count_reason(item(1, dist=True, call="all"), s) == "all"
    assert no_count_reason(item(1, dist=True), s) == "uncalled"
    assert no_count_reason(item(1, call="all", raid=True, quality=3), s) == "all"
    assert no_count_reason(item(1, call="off", raid=True, quality=3), s) == "offspec"
    assert no_count_reason(item(1, raid=True, quality=3), s) == "grade"
    assert no_count_reason(item(1, dist=True, call="main", raid=True, quality=3), s) is None


def test_badge():
    assert badge(item(1, manual=False), True) == "빼", "손으로 0득"
    assert badge(item(1, manual=False, excluded=True), False) == "빼"
    assert badge(item(1, manual=True, excluded=True), False) == "", "손으로 1득은 배지가 없다"
    assert badge(item(1, manual=True), True) == "차", "차비 기록은 그대로 보인다"
    assert badge(item(1, manual=True, held=True), False) == "보" and badge(item(1, manual=False, held=True), False) == "보"
    assert badge(item(1, excluded=True, held=True), False) == "선", "그 밖에는 지금 차례: 선 > 도 > 보 > 빼 > 부"
    assert badge(item(1, recipe=True, held=True), False) == "도"
    assert badge(item(1, held=True, noCount=True), False) == "보"
    assert badge(item(1, noCount=True, call="off"), False) == "빼"
    assert badge(item(1, call="off"), False) == "부" and badge(item(1, offspec=True), False) == "부"
    assert badge(item(1, dist=True, call="all"), False) == "" and badge(item(1, dist=True), False) == "", \
        "전원 판과 부른 판이 없는 템은 배지 없이 흐리다"


def test_toggle_flips_and_returns_to_auto():
    s = {}
    it = item(1, raid=True, dist=True)
    assert toggle_count(it, s) is True and it["manual"] is True and counts(it, s), "부른 판 없는 템을 1득으로"
    assert toggle_count(it, s) is False and it.get("manual") is None and not counts(it, s), \
        "자동과 같아지면 손으로 정한 값을 지운다"
    main = item(2, raid=True, dist=True, call="main")
    toggle_count(main, s)
    assert main["manual"] is False and not counts(main, s)
    toggle_count(main, s)
    assert main.get("manual") is None and counts(main, s)


def test_toggle_held_sets_hand_out_value():
    s = {}
    it = item(1, raid=True, dist=True, call="main", held=True)
    toggle_count(it, s)
    assert it["manual"] is False and it["held"] is True, "보관 템: 공장 득은 그대로 두고 넘길 값만 정한다"
    assert not counts(it, s) and not counts_unheld(it, s)
    it["held"] = None                         # 거래로 넘김(Trades.lua MoveItems)
    assert not counts(it, s), "넘긴 뒤에는 정해 둔 0득"


def test_toggle_cleans_old_no_count():
    s = {}
    it = item(1, noCount=True)
    toggle_count(it, s)
    assert it.get("noCount") is None and it.get("manual") is None and counts(it, s), "예전 빼기를 누르면 자동 1득"
    dist = item(2, raid=True, dist=True, noCount=True)
    toggle_count(dist, s)
    assert dist.get("noCount") is None and dist["manual"] is True and counts(dist, s)


def test_set_call_clears_manual():
    s = {}
    it = item(1, raid=True, dist=True, manual=True, offspec=True, noCount=True)
    set_call(it, "all")
    assert it["call"] == "all", it
    assert it.get("manual") is None and it.get("offspec") is None and it.get("noCount") is None, it
    assert not counts(it, s), "손으로 정한 뒤에 부르면 부른 판을 따른다"
    toggle_count(it, s)
    assert counts(it, s) and it["manual"] is True, "그 뒤에 누르면 다시 손으로 정한 값"


def test_toggle_reserve_clears_manual():
    s = {}
    it = item(1, manual=True)
    toggle_reserve(it)
    assert it["excluded"] is True and it.get("manual") is None and not counts(it, s), "선입을 붙이면 0득(선)"
    assert badge(it, False) == "선"
    toggle_reserve(it)
    assert it.get("excluded") is None and counts(it, s)


def test_loot_flags_dist_for_any_receiver():
    f = loot_flags("raid", "Jiho", ME, None, True, None)
    assert f["raid"] and f["dist"] and not f.get("held"), "공장이 시체에서 바로 준 템: 나눈 템이고 보관은 아님"
    f = loot_flags("raid", ME, ME, None, True, None)
    assert f["dist"] and f["held"] and f["wasHeld"], "내가 먹은 나눌 템은 보관"
    f = loot_flags("raid", ME, ME, False, True, None)
    assert f["dist"] and not f.get("held"), "보관 설정을 끄면 보관만 빠진다"
    f = loot_flags("raid", "Jiho", ME, None, False, None)
    assert f["raid"] and not f.get("dist"), "공대원으로 갈 때(전리품 담당이 아님)"
    f = loot_flags("party", ME, ME, None, True, None)
    assert not f.get("raid") and not f.get("dist") and not f.get("held"), "5인 기록은 그대로"


def test_loot_flags_call_from_called_round():
    main = {"kind": "main", "winner": "Jiho", "explicit": True}
    assert loot_flags("raid", "Jiho", ME, None, True, main)["call"] == "main"
    assert loot_flags("raid", "Bram", ME, None, True, main)["call"] == "main", "승자와 달라도 그 판의 템"
    f = loot_flags("raid", ME, ME, None, True, {"kind": "off", "winner": None, "explicit": True})
    assert f["held"] and f["call"] == "off", "내가 먹어 보관하는 템에도 붙는다"
    f = loot_flags("raid", ME, ME, None, True, {"kind": "main", "winner": ME, "explicit": True})
    assert not f.get("held") and f["call"] == "main", "그 판에서 내가 이겨 받은 템은 보관하지 않는다"
    f = loot_flags("raid", "Jiho", ME, None, True, {"kind": "main", "winner": "Jiho", "explicit": False})
    assert f.get("call") is None, "종류 말 없이 연 판(인원수 주사위)은 부른 판이 아니다"
    assert loot_flags("party", "Jiho", ME, None, False, main)["call"] == "main", "5인 기록에도 붙는다"


def test_recordable():
    assert recordable(BOP, 2, 4, False) and recordable(BOP, 4, 2, True)
    assert not recordable(BOE, 4, 4, False), "5인·공대원 기록의 착귀는 기록하지 않는다"
    assert recordable(BOE, 3, 4, True), "공격대에서 내가 나눈 착귀는 기록한다"
    assert not recordable(BOE, 1, 4, True), "잡템 등급은 착귀여도 아니다"
    assert not recordable(BOP, 4, CLASS_QUEST, True) and not recordable(BOE, 4, CLASS_QUEST, True), "퀘스트 템"
    assert not recordable(BOP, None, 4, True), "등급을 모르면 기록하지 않는다"
    assert not recordable(None, 4, 4, True) and not recordable(3, 4, 4, True), "귀속 없음, 사용 시 귀속"


def test_mark_target():
    items = [item(7, "Jiho"), item(7), item(7, held=True), item(8, held=True), item(7, held=True)]
    assert mark_target(items, 7, ME) is items[2], "보관인 내 템 가운데 오래된 것"
    items[2]["held"] = None
    items[4]["held"] = None
    assert mark_target(items, 7, ME) is items[4], "보관이 없으면 부른 판이 없는 내 템 가운데 새것"
    items[4]["call"] = "main"
    assert mark_target(items, 7, ME) is items[2], \
        "이미 부른 템은 고쳐 쓰지 않는다: 부른 대로 센 지난 템의 득이 바뀌지 않게(코드 검토 뒤)"
    items[2]["sale"] = {"who": "Bram"}
    assert mark_target(items, 7, ME) is items[1], "판 기록이 있는 템은 뺀다"
    items[1]["offspec"] = True
    assert mark_target(items, 7, ME) is None, "예전 부특 표시도 부른 판으로 본다"
    assert mark_target(items, 9, ME) is None


def test_mark_target_prefers_uncalled_held():
    x1, x2 = item(7, held=True, call="main"), item(7, held=True)
    assert mark_target([x1, x2], 7, ME) is x2, \
        "같은 템 둘을 차례로 부르면 두 번째 부름은 아직 안 부른 보관 템에(첫 템은 앞 판 승자 몫, 두 번째 코드 검토 뒤)"
    assert mark_target([x1], 7, ME) is x1, "보관 템이 모두 불렸으면 첫 보관 템(같은 템을 다시 부름)"
    loose = item(7)
    assert mark_target([loose], 7, ME, held_only=True) is None and mark_target([loose], 7, ME) is loose, \
        "heldOnly(ns.ResolveHeld)는 보관 템만"
    assert mark_target([x1, x2, loose], 7, ME, held_only=True) is x2


def test_mark_call():
    items = [item(7, "Jiho"), item(7, manual=False), item(7, held=True)]
    target = mark_call(items, 7, ME, "main")
    assert target is items[2] and items[2]["call"] == "main", "보관인 내 템을 먼저"
    assert items[1].get("call") is None and items[1]["manual"] is False
    assert mark_call(items, 9, ME, "off") is None


if __name__ == "__main__":
    testkit.main(globals())
