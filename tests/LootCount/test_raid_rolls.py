"""Loot Ledger 공격대 주사위 모의(2026-12-03): Rolls.lua·MasterLoot.lua·LootCount.lua의 같은 이름 함수를
같은 갈래로 흉내 낸다. 판 종류 말 찾기(RoundKind), 종류별 규칙(ModeFor), 줄 수와 높이(MaxRows), 부르는 글
(CallLine), 공지 첫 줄(AnnounceHead), 지난 판 마무리(FinishRound: 내가 이긴 판이면 보관 풀기), [부르기] 목록
(ns.MyItems), 지금 판 알려 주기(ns.RoundFor). 설계: docs/LootCount/plans/2026-12-03-raid-support-design.md.
이름은 모두 지어낸 것이다."""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))
import testkit  # noqa: E402
import test_raid_count as count  # noqa: E402

ME = count.ME
LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[에테르 칼날]|h|r"
MODE = {"need": "저득 우선", "nogain": "무득자만", "high": "높은 수", "low": "낮은 수"}   # Rolls.lua KO
KIND = {"main": "주특", "off": "부특"}
OFF_WORDS = ("부특", "off spec", "offspec", "off-spec")
MAIN_WORDS = ("주특", "main spec", "mainspec", "main-spec")
ROLL_HEADER, ROLL_ROW, ROLL_FOOTER = 50, 20, 58
PARTY_ROWS, RAID_ROWS = 5, 12
CALL = {  # MasterLoot.lua KO
    "recipe": "[주사위] %s 바로 배울 수 있는 분만 굴려 주세요",
    "any": "[주사위] %s 모두 굴려 주세요",
    "need": "[주사위] %s 필요한 분만 굴려 주세요",
    "line": "[주사위] %s 굴려 주세요",
    "main": "[주사위] %s 주특만 굴려 주세요 (%s)",
    "off": "[주사위] %s 부특 굴려 주세요 (%s)",
    "noCount": "득 안 셈",
}


def link_id(link):
    found = re.search(r"item:(\d+)", link) if isinstance(link, str) else None
    return int(found.group(1)) if found else None


# --- Rolls.lua와 같은 갈래 ---
def round_kind(text):
    """RoundKind: 템 링크를 뺀 채팅 줄에서 '부특'과 '주특' 가운데 마지막에 나온 말. 둘 다 없으면 None."""
    plain = re.sub(r"\|H.*?\|h.*?\|h", "", text).lower()
    off = max(plain.rfind(word) for word in OFF_WORDS)
    main = max(plain.rfind(word) for word in MAIN_WORDS)
    if off < 0 and main < 0:
        return None
    return "off" if off > main else "main"


def mode_for(kind, s):
    """ModeFor: 주특은 기본 승자 규칙(db.rollMode, 기본 저득 우선), 부특은 부특 규칙(db.offspecMode, 기본 높은 수)."""
    if kind == "off":
        return s.get("offspecMode") or "high"
    return s.get("rollMode") or "need"


def max_rows(raid):
    return RAID_ROWS if raid else PARTY_ROWS


def frame_height(rolls, raid):
    return ROLL_HEADER + max(min(rolls, max_rows(raid)), 1) * ROLL_ROW + ROLL_FOOTER


def thumb(total, scroll, rows):
    height = rows * ROLL_ROW
    size = max(12, height * rows // total)
    return size, (height - size) * scroll / (total - rows)


def announce_head(link, kind, mode):
    return (link + " · " if link else "") + KIND[kind] + " · " + MODE[mode]


def held_target(items, id_, me):
    for it in items:
        if it["id"] == id_ and it["owner"] == me and it.get("held") and not it.get("sale"):
            return it
    return None


def finish_round(items, round_, me):
    """FinishRound: 승자가 나이고 템을 아는 판이면 한 번만(resolved) 보관을 푼다. 검토 뒤(2026-12-03) 판의 출처를 본다:
    [부르기]로 고른 판(record)은 그 기록만, 시체에서 굴린 판(source corpse)은 건너뛴다(받을 때 AddLoot가 정한다),
    채팅으로 시작한 판은 그 템의 내 보관 기록 가운데 오래된 것."""
    if not round_.get("item") or round_.get("winner") != me or round_.get("resolved"):
        return False
    round_["resolved"] = True
    record = round_.get("record")
    if record is not None:
        if record.get("held"):
            record["held"] = None
            return True
        return False
    if round_.get("source") == "corpse":
        return False
    target = held_target(items, link_id(round_["item"]), me)
    if target:
        target["held"] = None
        return True
    return False


def redo(round_):
    """[새 판]: 같은 템·종류·출처·고른 기록으로 다시 굴린다. 버린 판은 마무리하지 않는다."""
    round_["resolved"] = True
    return {key: round_.get(key) for key in ("item", "kind", "record", "source", "test")}


def set_kind_mark(round_, kind, items, me):
    """SetKind(kind, mark): 부특 표시를 붙이거나 지울 기록. 고른 판은 그 기록, 시체 판은 없음(AddLoot가 붙인다),
    채팅 판은 MarkTarget."""
    target = round_.get("record")
    if target is None and round_.get("source") != "corpse" and round_.get("item"):
        target = count.mark_target(items, link_id(round_["item"]), me)
    if target is not None:
        target["offspec"] = True if kind == "off" else None
    return target


def chat_kind(text, mine):
    """OnGroupChat: 판 종류는 내가 쓴 줄에서만 읽는다(검토 뒤). 남의 '부특도 돼요?'로 바뀌지 않게."""
    return round_kind(text) if mine else None


def same_item(a, b):
    """같은 템인지: 링크 글자가 아니라 템 아이디로(다른 사람이 올린 링크는 레벨 칸 등이 다를 수 있다)."""
    return link_id(a) is not None and link_id(a) == link_id(b)


def round_for(round_, id_, test):
    """ns.RoundFor: 지금 판이 그 템의 판이면 {kind, winner}(테스트 판과 실제 기록은 섞지 않는다)."""
    if not round_ or not round_.get("item") or link_id(round_["item"]) != id_ or bool(round_.get("test")) != test:
        return None
    return {"kind": round_["kind"], "winner": round_.get("winner")}


# --- MasterLoot.lua CallLine ---
def call_line(link, class_id, bind, kind, raid, s):
    if class_id == 9:
        return CALL["recipe"] % link
    if bind == 2:
        return CALL["any"] % link
    if kind == "off":
        note = MODE[mode_for("off", s)]
        if s.get("offspecCounts") is not True:
            note += ", " + CALL["noCount"]
        return CALL["off"] % (link, note)
    if raid:
        return CALL["main"] % (link, MODE[mode_for("main", s)])
    if bind == 1:
        return CALL["need"] % link
    return CALL["line"] % link


# --- LootCount.lua ns.MyItems ---
def my_items(items, me):
    held, other = [], []
    for it in reversed(items):
        if it["owner"] == me and not it.get("sale"):
            (held if it.get("held") else other).append(it)
    return held + other


def item(id_, owner=ME, **flags):
    return count.item(id_, owner, **flags)


# --- 시험 ---
def test_round_kind_words():
    assert round_kind(LINK + " 주특만 굴려 주세요 (저득 우선)") == "main"
    assert round_kind("[주사위] " + LINK + " 부특 굴려 주세요 (높은 수, 득 안 셈)") == "off"
    assert round_kind(LINK + " 주특 없어서 부특 굴려요") == "off", "마지막에 나온 말을 따른다"
    assert round_kind(LINK + " 부특 말고 주특만") == "main"
    assert round_kind(LINK + " 굴려 주세요") is None, "말이 없으면 정하지 않는다"
    assert round_kind(LINK + " Off Spec roll please") == "off" and round_kind(LINK + " MAINSPEC only") == "main"


def test_round_kind_ignores_item_names():
    sneaky = "|cffa335ee|Hitem:1::::::::60:::::|h[부특의 망토]|h|r 주특만 굴려 주세요"
    assert round_kind(sneaky) == "main", "템 이름 속 말은 보지 않는다"
    assert round_kind("|cffa335ee|Hitem:1::::::::60:::::|h[주특의 반지]|h|r") is None


def test_mode_for_kind():
    assert mode_for("main", {}) == "need" and mode_for("off", {}) == "high", "기본: 주특 저득 우선, 부특 높은 수"
    assert mode_for("main", {"rollMode": "high"}) == "high"
    assert mode_for("off", {"offspecMode": "need"}) == "need"


def test_rows_and_height():
    assert max_rows(True) == 12 and max_rows(False) == 5
    assert frame_height(0, False) == frame_height(1, True) == 50 + 20 + 58, "빈 판도 한 줄"
    assert frame_height(9, False) == 50 + 5 * 20 + 58, "5인은 5줄까지"
    assert frame_height(9, True) == 50 + 9 * 20 + 58, "공격대는 굴린 수만큼"
    assert frame_height(30, True) == 50 + 12 * 20 + 58, "12줄까지"


def test_thumb_uses_rows():
    assert thumb(14, 0, 12) == (205, 0.0), "14명, 12줄: 손잡이 205, 맨 위"
    assert thumb(14, 2, 12) == (205, 35.0), "맨 아래까지 내리면 남은 자리만큼"
    assert thumb(40, 0, 5)[0] == 12, "손잡이는 12보다 짧지 않다"


def test_call_lines():
    s = {}
    assert call_line(LINK, 9, 1, "main", True, s) == "[주사위] " + LINK + " 바로 배울 수 있는 분만 굴려 주세요"
    assert call_line(LINK, 4, 2, "off", True, s) == "[주사위] " + LINK + " 모두 굴려 주세요", "착귀는 종류와 상관없다"
    assert call_line(LINK, 4, 1, "main", True, s) == "[주사위] " + LINK + " 주특만 굴려 주세요 (저득 우선)"
    assert call_line(LINK, 4, 1, "off", True, s) == "[주사위] " + LINK + " 부특 굴려 주세요 (높은 수, 득 안 셈)"
    assert call_line(LINK, 4, 1, "off", False, {"offspecCounts": True, "offspecMode": "need"}) == \
        "[주사위] " + LINK + " 부특 굴려 주세요 (저득 우선)", "부특도 1득이면 꼬리 없음, 5인도 같은 부특 글"
    assert call_line(LINK, 4, 1, "main", False, s) == "[주사위] " + LINK + " 필요한 분만 굴려 주세요", "5인은 지금 글"
    assert call_line(LINK, None, None, "main", False, s) == "[주사위] " + LINK + " 굴려 주세요", "템 정보 전"
    assert call_line(LINK, None, None, "main", True, s) == "[주사위] " + LINK + " 주특만 굴려 주세요 (저득 우선)"


def test_announce_head():
    assert announce_head(LINK, "main", "need") == LINK + " · 주특 · 저득 우선"
    assert announce_head(LINK, "off", "high") == LINK + " · 부특 · 높은 수"
    assert announce_head(None, "main", "nogain") == "주특 · 무득자만"


def test_finish_round_resolves_my_win():
    items = [item(19019, held=True), item(19019, held=True), item(7, held=True)]
    assert finish_round(items, {"item": LINK, "winner": ME}, ME), "내가 이긴 판(채팅으로 시작)"
    assert items[0].get("held") is None and items[1]["held"] is True, "오래된 보관 하나만 푼다"
    assert not finish_round(items, {"item": LINK, "winner": "Jiho"}, ME), "남이 이긴 판은 거래로 넘길 때 풀린다"
    assert not finish_round(items, {"item": None, "winner": ME}, ME), "템을 모르는 판"
    assert not finish_round(items, {"item": LINK, "winner": None}, ME), "승자 없는 판"


def test_finish_round_uses_picked_record():
    first, second = item(19019, held=True), item(19019, held=True)
    r = {"item": LINK, "winner": ME, "record": second, "source": "pick"}
    assert finish_round([first, second], r, ME)
    assert first["held"] is True and second.get("held") is None, "[부르기]로 고른 그 기록을 푼다"


def test_finish_round_skips_corpse_rounds():
    bag = item(19019, held=True)
    r = {"item": LINK, "winner": ME, "source": "corpse"}
    assert not finish_round([bag], r, ME) and bag["held"] is True, "시체에서 굴린 판: 받을 때 AddLoot가 정한다"


def test_finish_round_once():
    items = [item(19019, held=True), item(19019, held=True)]
    r = {"item": LINK, "winner": ME}
    assert finish_round(items, r, ME) and not finish_round(items, r, ME), "공지와 새 판이 겹쳐도 한 번만"
    assert items[1]["held"] is True


def test_redo_discards_result():
    items = [item(19019, held=True)]
    r = {"item": LINK, "winner": ME, "record": items[0], "source": "pick", "kind": "main", "test": False}
    again = redo(r)
    assert not finish_round(items, r, ME) and items[0]["held"] is True, "[새 판]으로 버린 판은 마무리하지 않는다"
    assert again["record"] is items[0] and again["source"] == "pick" and again.get("resolved") is None


def test_set_kind_marks():
    first, second = item(19019), item(19019)
    picked = {"item": LINK, "record": second, "source": "pick"}
    assert set_kind_mark(picked, "off", [first, second], ME) is second and second["offspec"] is True
    assert first.get("offspec") is None
    chat = {"item": LINK}
    assert set_kind_mark(chat, "off", [first, second], ME) is first, "채팅으로 시작한 판은 내 기록 가운데 고른다"
    assert set_kind_mark({"item": LINK, "source": "corpse"}, "off", [first, second], ME) is None
    assert set_kind_mark(picked, "main", [first, second], ME) is second and second["offspec"] is None


def test_kind_only_from_my_lines():
    line = "[주사위] " + LINK + " 부특 굴려 주세요"
    assert chat_kind(line, True) == "off"
    assert chat_kind(line, False) is None, "남이 쓴 '부특도 돼요?' 같은 줄로 판 종류를 바꾸지 않는다"


def test_same_item_by_id():
    other = "|cffa335ee|Hitem:19019::::::::58:::::|h[에테르 칼날]|h|r"
    assert same_item(LINK, other), "레벨 칸이 달라도 같은 템"
    assert not same_item(LINK, "|cffa335ee|Hitem:7::::::::60:::::|h[가]|h|r") and not same_item(None, LINK)


def test_my_items_order():
    items = [item(1, held=True), item(2), item(3, "Jiho"), item(4, held=True), item(5, sale={"who": "Bram"}),
             item(6)]
    assert [it["id"] for it in my_items(items, ME)] == [4, 1, 6, 2], "보관 먼저 새것부터, 그다음 나머지 새것부터"


def test_round_for():
    r = {"item": LINK, "test": False, "kind": "off", "winner": "Jiho"}
    assert round_for(r, 19019, False) == {"kind": "off", "winner": "Jiho"}
    assert round_for(r, 7, False) is None, "다른 템"
    assert round_for(r, 19019, True) is None, "테스트 판과 실제 기록은 섞지 않는다"
    assert round_for(None, 19019, False) is None and round_for(dict(r, item=None), 19019, False) is None


if __name__ == "__main__":
    testkit.main(globals())
