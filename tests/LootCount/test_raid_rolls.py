"""Loot Ledger 공격대 주사위 모의(2026-12-03): Rolls.lua·MasterLoot.lua·LootCount.lua의 같은 이름 함수를
같은 갈래로 흉내 낸다. 판 종류 말 찾기(RoundKind), 종류별 규칙(ModeFor), 줄 수와 높이(MaxRows), 부르는 글
(CallLine), 공지 첫 줄(AnnounceHead), 지난 판 마무리(FinishRound: 내가 이긴 판이면 보관 풀기), [부르기] 목록
(ns.MyItems), 지금 판 알려 주기(ns.RoundFor). 설계: docs/LootCount/plans/2026-12-03-raid-support-design.md.
2026-12-06 부른 대로 셈(2026-12-06-count-by-call-design.md): 판 종류 셋(주특·부특·전원), 판 종류를 바꾸면 붙는
부른 판(SetKind), 채팅으로 여는 판(ChatCall), 돌아온 줄(ns.WasSent), 닫는 링크, 재주사위는 동수자만(RematchOnly),
지난 판(ns.RoundFor), 빈 판은 60초 기다림(AddRoll), 같은 템의 새 판이 이어 받는 것(CarryFrom).
2026-12-07 판의 템 바꾸기(2026-12-07-roll-item-change-design.md): 최근 링크(RememberLink), 바꿀 수 있는지
(CanChangeItem), 바꾸기(ChangeItem). 이름은 모두 지어낸 것이다."""
import pathlib
import re
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))
import testkit  # noqa: E402
import test_count_by_call as calls  # noqa: E402

ME = calls.ME
LINK = "|cffa335ee|Hitem:19019::::::::60:::::|h[에테르 칼날]|h|r"
OTHER = "|cff0070dd|Hitem:7::::::::60:::::|h[다른 템]|h|r"
MODE = {"need": "저득 우선", "nogain": "무득자만", "high": "높은 수", "low": "낮은 수"}   # Rolls.lua KO
KIND = {"main": "주특", "off": "부특", "all": "전원"}
KIND_NONE = "없음"           # 부르지 않은 판의 종류 버튼(Rolls.lua ROLL_KIND_none)
OFF_WORDS = ("부특", "off spec", "offspec", "off-spec")
MAIN_WORDS = ("주특", "main spec", "mainspec", "main-spec")
ALL_WORDS = ("전원", "everyone")        # "모두"는 넣지 않는다: "주특 있는 분 모두 굴려 주세요"
ROLL_HEADER, ROLL_ROW, ROLL_FOOTER = 50, 20, 58
ROUND_IDLE_SECONDS, LATE_ITEM_SECONDS = 30, 15
ITEM_LINK_SECONDS = 60       # 판이 시작되기 전 이 시간 안에 올라온 템 링크를 그 판의 템으로 본다
SENT_SECONDS = 10            # 애드온이 올린 줄이 내 채팅으로 돌아오는 것으로 보는 시간(LootCount.lua)
PAST_ROUND_SECONDS = 300     # 지난 판을 AddLoot가 찾는 시간
PARTY_ROWS, RAID_ROWS = 5, 12
CALL = {  # MasterLoot.lua KO
    "recipe": "[주사위] %s 바로 배울 수 있는 분만 굴려 주세요",
    "any": "[주사위] %s 모두 굴려 주세요",
    "need": "[주사위] %s 필요한 분만 굴려 주세요",
    "line": "[주사위] %s 굴려 주세요",
    "main": "[주사위] %s 주특만 굴려 주세요 (%s)",
    "mainBoe": "[주사위] %s 주특 즉시 착용자만 굴려 주세요 (%s)",
    "off": "[주사위] %s 부특 굴려 주세요 (%s)",
    "all": "[주사위] %s 전원 굴려 주세요 (%s)",
    "noCount": "득 안 셈",
}


def link_id(link):
    found = re.search(r"item:(\d+)", link) if isinstance(link, str) else None
    return int(found.group(1)) if found else None


# --- Rolls.lua와 같은 갈래 ---
def round_kind(text):
    """RoundKind: 템 링크를 뺀 채팅 줄에서 '주특', '부특', '전원' 가운데 마지막에 나온 말. 없으면 None."""
    plain = re.sub(r"\|H.*?\|h.*?\|h", "", text).lower()
    best, kind = -1, None
    for name, words in (("main", MAIN_WORDS), ("off", OFF_WORDS), ("all", ALL_WORDS)):
        at = max(plain.rfind(word) for word in words)
        if at > best:
            best, kind = at, name
    return kind


def mode_for(kind, s):
    """ModeFor: 주특은 기본 승자 규칙(db.rollMode, 기본 저득 우선), 부특은 부특 규칙(db.offspecMode, 기본 높은 수),
    전원은 늘 높은 수."""
    if kind == "all":
        return "high"
    if kind == "off":
        return s.get("offspecMode") or "high"
    return s.get("rollMode") or "need"


def next_kind(kind):
    """ToggleKind(NEXT_KIND): 종류 버튼은 주특 → 부특 → 전원 → 주특."""
    return {"main": "off", "off": "all", "all": "main"}[kind]


def toggle_kind(round_):
    """ToggleKind: 부르지 않은 판(종류를 정하지 않은 판)은 처음 누르면 주특, 그 뒤로는 next_kind."""
    return next_kind(round_["kind"]) if round_.get("explicit") else "main"


def kind_label(round_):
    """RefreshRolls 종류 버튼 글: 부른 판이면 종류, 아니면 '없음'(기록에 판 종류를 붙이지 않는 판)."""
    return KIND[round_["kind"]] if round_.get("explicit") else KIND_NONE


def max_rows(raid):
    return RAID_ROWS if raid else PARTY_ROWS


def frame_height(rolls, raid):
    return ROLL_HEADER + max(min(rolls, max_rows(raid)), 1) * ROLL_ROW + ROLL_FOOTER


def thumb(total, scroll, rows):
    height = rows * ROLL_ROW
    size = max(12, height * rows // total)
    return size, (height - size) * scroll / (total - rows)


def announce_head(link, kind, mode):
    """AnnounceHead: "[템] · 주특 · 저득 우선". 부르지 않은 판(kind None)은 종류를 쓰지 않는다."""
    parts = ([link] if link else []) + ([KIND[kind]] if kind else []) + [MODE[mode]]
    return " · ".join(parts)


def held_target(items, id_, me):
    """ns.ResolveHeld: MarkTarget(heldOnly). 그 템의 내 보관 기록, 아직 부른 판이 없는 것을 먼저(세 번째 코드 검토 뒤)."""
    return calls.mark_target(items, id_, me, held_only=True)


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
    """[새 판]: 같은 템·종류·출처·고른 기록으로 다시 굴린다. 부른 판인지(explicit)와 그 판의 기록(records),
    이 판이 부른 판을 붙인 기록과 그 전 값, 붙인 종류(marked, markedBefore, markedCall)도 이어 간다. 버린 판은
    마무리하지 않는다."""
    round_["resolved"] = True
    return {key: round_.get(key) for key in ("item", "kind", "record", "source", "test", "explicit", "records",
                                             "marked", "markedBefore", "markedCall")}


def call_state(it):
    """view.CallState: 부르기 전 값(view.SetCall이 바꾸는 값)."""
    return {key: it.get(key) for key in ("call", "manual", "noCount", "offspec")}


def note_mark(round_, record, before, call):
    """NoteMark: 이 판이 부른 판을 처음 붙인 기록과 그 전 값을 적는다(템을 바꾸면 이 기록만 되살린다). 그 기록에
    마지막으로 붙인 종류(markedCall)도 적는다."""
    if record is not None and before is not None and round_.get("marked") is not record:
        round_["marked"], round_["markedBefore"] = record, before
    if record is not None and round_.get("marked") is record:
        round_["markedCall"] = call


def set_kind_call(round_, kind, items, me):
    """SetKind + MarkRound: 판 종류를 바꾸고 종류를 정해 부른 판으로 둔다(explicit). 부른 판을 붙일 기록은 고른 판의
    그 기록, 채팅 판은 처음 붙인 내 기록(없으면 MarkTarget으로 골라 기억한다), 시체 판은 그 판 동안 기록된 템
    (records, 아직 받지 않은 템은 받을 때 AddLoot가 붙인다). 붙인 기록 목록을 돌려준다."""
    round_["kind"], round_["explicit"] = kind, True
    marked = []
    record = round_.get("record")
    if record is None and round_.get("source") != "corpse" and round_.get("item"):
        record = calls.mark_target(items, link_id(round_["item"]), me)       # ns.MarkCall: 기록과 그 전 값
        before = call_state(record) if record is not None else None
        if record is not None:
            calls.set_call(record, kind)
        round_["record"] = record
        note_mark(round_, record, before, kind)
    elif record is not None:
        before = call_state(record)                                          # ns.SetCall이 돌려주는 전 값
        calls.set_call(record, kind)
        note_mark(round_, record, before, kind)
    if record is not None:
        marked.append(record)
    for rec in round_.get("records") or []:
        if rec is not record:
            calls.set_call(rec, kind)
            marked.append(rec)
    return marked


def chat_kind(text, mine, sent):
    """OnGroupChat: 판 종류는 내가 쓴 줄에서만 읽는다(검토 뒤). 남의 '부특도 돼요?'로 바뀌지 않게.
    애드온이 올린 줄(sent: 부르는 글, 결과 공지)이 돌아온 것도 읽지 않는다(2026-12-06)."""
    return round_kind(text) if mine and not sent else None


def last_item_kind(round_, link, text, mine, sent):
    """OnGroupChat lastItem.kind: 첫 굴림이 새 판을 열 때(AddRoll) 쓸 종류. 내가 쓴 줄은 종류 말(chat_kind).
    애드온이 올린 줄이 돌아온 것은 글 대신, 지금 판이 그 템의 부른 판이면 그 종류(코드 검토 뒤 2026-12-06:
    30초 뒤 늦은 굴림이 여는 새 판도 예전처럼 부른 판으로 남게). 돌아온 줄은 내 줄만(OnGroupChat의 sent)."""
    sent = sent and mine
    if sent:
        if round_ and round_.get("explicit") and same_item(round_.get("item"), link):
            return round_["kind"]
        return None
    return chat_kind(text, mine, sent)


def plain_line(text):
    """view.PlainLine: 색과 링크를 걷어 보이는 글만(링크는 [이름]). 서버가 링크 칸을 바꿔 돌려줘도 같게.
    색은 |cffxxxxxx와 포에버 링크의 |cnIQ4: 둘 다 걷는다(코드 검토 뒤)."""
    text = re.sub(r"\|c[0-9a-fA-F]{8}", "", text)
    text = re.sub(r"\|cn[^:]*:", "", text).replace("|r", "")
    return re.sub(r"\|H.*?\|h(.*?)\|h", r"\1", text)


def was_sent(sent, text, now):
    """ns.WasSent: 애드온이 SENT_SECONDS초 안에 올린 줄과 보이는 글이 같은지."""
    plain = plain_line(text)
    return any(entry["plain"] == plain and now - entry["at"] <= SENT_SECONDS for entry in sent)


def chat_call(round_, link, kind, now, testing):
    """ChatCall(4-1): 내 줄의 종류 말로 판 열기. None(종류 말 없음, 테스트 중), "adopt"(템 모르는 판에 붙임),
    "adjust"(같은 템: 아직 아무도 안 굴렸거나, 굴리는 중인 부르지 않은 판. 굴림은 두고 종류만 맞춤),
    "keep"(같은 템·종류로 부른 판: 재촉이나 손으로 쓴 결과 줄. 끝난 판이어도 다시 굴리면 첫 굴림이 새 판을 연다),
    "new"(새 판). 코드 검토 뒤 2026-12-06: 부르지 않은 판도 종류를 붙이고, 끝난 판의 같은 종류 줄은 판을 두게.
    두 번째 검토 뒤: 닫히거나 잠긴 판도 같은 종류 줄이면 둔다(N2: 손으로 쓴 결과 줄이 정해진 판을 갈지 않게).
    다만 그 판의 템이 이미 갔거나(handed_out) [결과 공지]를 했으면 같은 템 두 번째 부름이라 새 판(N3)."""
    if kind is None or testing:
        return None
    if not round_ or round_.get("test"):
        return "new"
    if not round_.get("item"):
        return "adopt" if not round_.get("closed") and now - round_["started"] <= LATE_ITEM_SECONDS else "new"
    if not same_item(round_["item"], link):
        return "new"
    same = bool(round_.get("explicit")) and kind == round_["kind"]
    if round_["rolls"] == 0:
        return "adjust" if same or not (round_.get("locked") or round_.get("closed")) else "new"
    if same and not handed_out(round_, ME) and not round_.get("announced"):
        return "keep"
    if round_.get("closed") or round_.get("locked") or round_.get("explicit"):
        return "new"
    return "adjust" if now - round_["last"] <= ROUND_IDLE_SECONDS else "new"


def adjust_round(round_, kind, now):
    """OnGroupChat "adjust": 아무도 안 굴린 판은 기다리는 시간을 다시 잰다. 다시 부른 판이니 잠금도 푼다. 종류가
    다르거나 부르지 않은 판이면 종류를 붙인다(SetKind). 종류를 붙였으면 True."""
    if round_["rolls"] == 0:
        round_["last"] = now
    round_["locked"] = None
    if kind != round_["kind"] or not round_.get("explicit"):
        round_["kind"], round_["explicit"] = kind, True
        return True
    return False


def handed_out(round_, me):
    """HandedOut: 판의 템이 이미 누군가에게 갔는지. 그 판 동안 기록된 템(records, 시체에서 나눔)이 있거나, 판의 내
    기록(record)을 거래로 넘겼다(판 기록 sale, 다른 사람 몫)."""
    record = round_.get("record")
    return bool(round_.get("records")) or (record is not None and (bool(record.get("sale")) or record["owner"] != me))


def carry_from(round_, link, me, test):
    """CarryFrom: 같은 템의 새 판(채팅으로 다시 부름, 늦은 굴림)이 지금 판에서 이어 받는 것. 시체 판·고른 판이라는
    출처(source)와 판의 내 기록(record). 기록은 아직 가지 않았고(handed_out 아님) 승자가 없을 때만 잇는다. 승자가
    있어도 보관이 아닌 템(5인 기록 등)은 종류를 바꿔 다시 부른 것이라 잇는다(내가 이긴 판은 빼고). 보관 템은 그
    승자 몫이라 같은 템을 또 부르면 다음 템이다(MarkTarget이 아직 안 부른 보관 템을 고른다).
    두 번째 코드 검토 뒤 2026-12-06: N1(다른 종류로 다시 부르면 MarkTarget이 이미 부른 템을 고르지 않아 처음 기록이
    옛 종류로 남음), N4(늦은 굴림이 연 시체 판의 새 판이 내 가방 템을 고침). 세 번째 검토 뒤(M2): 판의 템이 이미
    갔으면(handed_out) 출처도 잇지 않는다. 같은 템을 또 부르면 다음 템이다."""
    if (not round_ or not same_item(round_.get("item"), link) or bool(round_.get("test")) != test
            or handed_out(round_, me)):
        return {}
    out = {}
    if round_.get("source"):
        out["source"] = round_["source"]
    record, winner = round_.get("record"), round_.get("winner")
    if record is not None and (winner is None or (winner != me and not record.get("held"))):
        out["record"] = record
        if winner is None and round_.get("marked") is record:    # 승자 없는 판의 부른 판은 이어 받는다(검토 뒤)
            out["marked"], out["markedBefore"] = record, round_.get("markedBefore")
            out["markedCall"] = round_.get("markedCall")
    return out


def fresh_call(round_, recent):
    """AddRoll: 첫 굴림이 여는 새 판이 기록에 부른 판을 붙이는지(MarkRound). 판이 둔(ChatCall keep) 내 줄, 곧 지난
    판의 마지막 굴림 뒤에 쓴 내 줄만이다. 지난 판의 부름이나 돌아온 줄(sent)이면 늦은 굴림이라 판 종류는 잇되 기록은
    건드리지 않는다(세 번째 코드 검토 M1: 늦은 굴림이 다음 보관 템을 써 버려, 그 뒤 다른 종류로 부르면 앞 판 승자의
    템이 바뀌었다)."""
    if not recent or not recent.get("kind") or recent.get("sent"):
        return False
    return round_ is None or recent["at"] > round_["last"]


def link_effect(round_, link, mine, sent, now):
    """OnGroupChat(4-2): 종류 말이 없는 템 링크. 템을 모르는 판은 15초 안이면 그 템으로 삼는다("adopt"). 다른 템이면
    굴림이 있는 판은 닫는다("close": 다음 굴림은 새 판, 종류·규칙 잠김). 아무도 안 굴린 판은 닫지 않고, 내 링크면
    잠그기만 한다("lock": 종류 버튼·규칙 메뉴만, 굴림은 그 판으로). 애드온이 올린 줄과 테스트 판은 그대로 둔다.
    코드 검토 뒤 2026-12-06: 앞 템 이야기로 올린 내 링크에 막 부른 판이 닫혀 굴림이 엉뚱한 템 판으로 가지 않게."""
    if not round_ or round_.get("test") or sent:
        return None
    if not round_.get("item") and now - round_["started"] <= LATE_ITEM_SECONDS:
        return "adopt"
    if same_item(round_.get("item"), link):
        return None
    if round_["rolls"] > 0:
        return "close"
    return "lock" if mine else None


def round_fresh(round_, now, testing):
    """AddRoll: 이 굴림이 새 판을 여는지. 판이 없거나 닫혔거나(지난 판) 테스트 여부가 다르거나, 마지막 굴림 뒤
    ROUND_IDLE_SECONDS초가 지났으면 새 판이다. 아직 아무도 굴리지 않은 판([부르기], 전리품 나누기, 채팅으로 연 판,
    [새 판])은 ITEM_LINK_SECONDS초까지 기다린다(2026-12-06: 돌아온 부르는 글에서는 종류를 읽지 않으니, 늦게 굴려도
    부른 판을 잃지 않게)."""
    if not round_ or round_.get("closed") or bool(round_.get("test")) != testing:
        return True
    return now - round_["last"] > round_idle(round_)


def round_idle(round_):
    """IdleSeconds: 마지막 굴림 뒤 판이 끝나는 시간. 아직 아무도 안 굴린 판은 ITEM_LINK_SECONDS."""
    return ROUND_IDLE_SECONDS if round_["rolls"] > 0 else ITEM_LINK_SECONDS


def round_state(round_, now):
    """RefreshRolls 상태 줄: 끝남(닫힌 판, 시간이 지남), 굴리는 중, 굴림 기다리는 중(아직 아무도 안 굴림).
    AddRoll(round_fresh)과 같은 시간을 쓴다(코드 검토 뒤)."""
    if round_.get("closed") or now - round_["last"] >= round_idle(round_):
        return "done"
    return "rolling" if round_["rolls"] > 0 else "waiting"


def rematch_only(round_, winner, tied, out):
    """RematchOnly(4-3): 승자 없이 끝난 판의 [새 판]은 동점자(동수 탈락을 끈 판) 또는 동수 탈락한 사람 모두만 받는다.
    아무도 굴리지 않았으면 지난 제한 그대로, 승자가 있으면 누구나(None)."""
    if winner:
        return None
    group = tied or out or None
    if not group:
        return round_.get("only")
    return {roll["key"] for roll in group}


def same_item(a, b):
    """같은 템인지: 링크 글자가 아니라 템 아이디로(다른 사람이 올린 링크는 레벨 칸 등이 다를 수 있다)."""
    return link_id(a) is not None and link_id(a) == link_id(b)


def round_for(round_, id_, test, past=(), now=0):
    """ns.RoundFor: 지금 판이 그 템의 판이면 {kind, winner, explicit, records}(테스트 판과 실제 기록은 섞지 않는다).
    explicit는 종류를 정해 부른 판인지, records는 그 판 동안 기록된 템(AddLoot가 더한다). 지금 판이 아니면 지난 판
    (past, 새것부터) 가운데 마지막 굴림이 PAST_ROUND_SECONDS초 안인 판을 찾는다(넘기기 전에 다음 템을 불렀을 때).
    지난 판의 승자는 바뀔 때 정해 둔 것(winnerKey)이다. 두 번째 코드 검토 뒤(N3): 지금 판의 승자가 그 판에서 이미
    템을 받았으면(판의 기록 record, 그 판 동안 기록된 템 records) 또 나온 같은 템의 승자가 아니다."""
    def matches(r):
        return bool(r) and bool(r.get("item")) and link_id(r["item"]) == id_ and bool(r.get("test")) == test

    if matches(round_):
        winner = round_.get("winner")
        got = ([round_["record"]] if round_.get("record") else []) + list(round_.get("records") or ())
        if winner is not None and any(rec.get("owner") == winner for rec in got):
            winner = None
        return {"kind": round_["kind"], "winner": winner, "explicit": bool(round_.get("explicit")),
                "records": round_.get("records")}
    for r in past:
        # 코드 검토 뒤: 이미 기록이 붙은 판(넘긴 템, 고른 기록)은 다음에 나온 같은 템의 판이 아니다.
        if matches(r) and now - r["last"] <= PAST_ROUND_SECONDS and not r.get("record") and not r.get("records"):
            return {"kind": r["kind"], "winner": r.get("winnerKey"), "explicit": bool(r.get("explicit")),
                    "records": r.get("records")}
    return None


# --- MasterLoot.lua CallLine ---
def call_line(link, class_id, bind, kind, raid, s):
    """CallLine: 도안은 종류와 상관없이 배울 수 있는 사람. 5인 기록의 착귀는 누구나(예전 그대로). 전원은 높은 수에
    득 안 셈. 부특은 부특 규칙(부특도 1득이 아니면 득 안 셈). 공격대 기록의 주특은 획귀 "주특만", 착귀 "주특 즉시
    착용자만". 5인 기록의 주특은 획귀면 필요한 사람, 템 정보를 못 불러왔으면 그냥 굴려 주세요."""
    if class_id == 9:
        return CALL["recipe"] % link
    if bind == 2 and not raid:
        return CALL["any"] % link
    if kind == "all":
        return CALL["all"] % (link, MODE[mode_for("all", s)] + ", " + CALL["noCount"])
    if kind == "off":
        note = MODE[mode_for("off", s)]
        if s.get("offspecCounts") is not True:
            note += ", " + CALL["noCount"]
        return CALL["off"] % (link, note)
    if raid:
        return CALL["mainBoe" if bind == 2 else "main"] % (link, MODE[mode_for("main", s)])
    if bind == 1:
        return CALL["need"] % link
    return CALL["line"] % link


RECENT_LINKS = 8             # 템 바꾸기 메뉴의 최근 링크 수


def remember_link(links, link):
    """RememberLink: 그룹 채팅에 올라온 템 링크. 같은 템(아이디)은 하나만, 새것부터 RECENT_LINKS개."""
    links[:] = [old for old in links if not same_item(old, link)]
    links.insert(0, link)
    del links[RECENT_LINKS:]


def can_change_item(round_, me):
    """CanChangeItem: 지금 판이 있고, 지난 판(닫힘·잠김)이 아니고, 템이 아직 안 갔고, 내가 이겨 마무리한 판이 아니고,
    결과를 공지한 판이 아니다."""
    return (round_ is not None and not (round_.get("closed") or round_.get("locked"))
            and not handed_out(round_, me) and not round_.get("resolved") and not round_.get("announced"))


def change_item(round_, link, record, items, me, last_item=None, target=None):
    """ChangeItem: 판의 템만 바꾼다(굴림·종류·규칙은 그대로, 채팅 없음). target(메뉴를 연 때의 판, 없으면 이 판)이
    지금 판이 아니면 하지 않는다. 이 판이 부른 판을 붙인 앞 템 기록(marked)은 이 판이 붙인 그대로(markedCall,
    손으로 정한 값 없음)일 때만 부르기 전 값으로 되살린다(본 창에서 손으로 바꿨으면 그 값이 이긴다). 부른 판이면
    새 템에 붙인다(MarkRound). 내 몫에서 고르면 고른 판(source "pick").
    같은 템을 링크로 고르거나 같은 기록을 고르면 그대로다. 마지막 링크가 앞 템이면 따라간다. 바꿨으면 True."""
    if (round_ if target is None else target) is not round_ or not can_change_item(round_, me):
        return False
    if same_item(round_.get("item"), link) and (record is None or record is round_.get("record")):
        return False
    old = round_.get("record")
    if old is not None and old is not record and round_.get("marked") is old:
        untouched = (old.get("call") == round_.get("markedCall") and old.get("manual") is None
                     and old.get("noCount") is None and old.get("offspec") is None)
        if untouched:
            old.update(round_.get("markedBefore") or {"call": None, "manual": None, "noCount": None, "offspec": None})
        round_["marked"] = round_["markedBefore"] = round_["markedCall"] = None
    if last_item and round_.get("item") and same_item(last_item["link"], round_["item"]):
        last_item["link"] = link
    round_["item"], round_["record"] = link, record
    if record is not None:
        round_["source"] = "pick"
    if round_.get("explicit"):
        set_kind_call(round_, round_["kind"], items, me)
    return True


# --- LootCount.lua ns.MyItems ---
def my_items(items, me):
    held, other = [], []
    for it in reversed(items):
        if it["owner"] == me and not it.get("sale"):
            (held if it.get("held") else other).append(it)
    return held + other


def item(id_, owner=ME, **flags):
    return calls.item(id_, owner, **flags)


# --- 시험 ---
def test_round_kind_words():
    assert round_kind(LINK + " 주특만 굴려 주세요 (저득 우선)") == "main"
    assert round_kind("[주사위] " + LINK + " 전원 굴려 주세요 (높은 수, 득 안 셈)") == "all"
    assert round_kind(LINK + " Everyone please roll") == "all"
    assert round_kind(LINK + " 주특 있는 분 모두 굴려 주세요") == "main", "'모두'는 전원 판 말이 아니다"
    assert round_kind(LINK + " 주특 없으면 전원") == "all", "마지막에 나온 말"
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
    assert mode_for("all", {"rollMode": "low", "offspecMode": "need"}) == "high", "전원은 늘 높은 수"


def test_next_kind():
    assert next_kind("main") == "off" and next_kind("off") == "all" and next_kind("all") == "main", "종류 버튼"
    assert toggle_kind({"kind": "main", "explicit": False}) == "main", "부르지 않은 판은 처음 누르면 주특"
    assert toggle_kind({"kind": "main", "explicit": True}) == "off"
    assert kind_label({"kind": "off", "explicit": True}) == "부특"
    assert kind_label({"kind": "main"}) == "없음", "부르지 않은 판은 '없음'(기록에 판 종류를 붙이지 않는다)"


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
    head = "[주사위] " + LINK
    assert call_line(LINK, 9, 1, "main", True, s) == head + " 바로 배울 수 있는 분만 굴려 주세요"
    assert call_line(LINK, 9, 2, "all", True, s) == head + " 바로 배울 수 있는 분만 굴려 주세요", "도안은 종류와 상관없다"
    assert call_line(LINK, 4, 2, "off", False, s) == head + " 모두 굴려 주세요", "5인 착귀는 종류와 상관없다"
    assert call_line(LINK, 4, 2, "all", False, s) == head + " 모두 굴려 주세요"
    assert call_line(LINK, 4, 2, "main", True, s) == head + " 주특 즉시 착용자만 굴려 주세요 (저득 우선)", "공격대 착귀"
    assert call_line(LINK, 4, 2, "main", True, {"rollMode": "nogain"}) == head + " 주특 즉시 착용자만 굴려 주세요 (무득자만)"
    assert call_line(LINK, 4, 2, "off", True, s) == head + " 부특 굴려 주세요 (높은 수, 득 안 셈)"
    assert call_line(LINK, 4, 2, "all", True, s) == head + " 전원 굴려 주세요 (높은 수, 득 안 셈)"
    assert call_line(LINK, 4, 1, "all", True, s) == head + " 전원 굴려 주세요 (높은 수, 득 안 셈)"
    assert call_line(LINK, 4, 1, "all", False, s) == head + " 전원 굴려 주세요 (높은 수, 득 안 셈)", "5인 획귀도 전원"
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
    assert announce_head(LINK, None, "need") == LINK + " · 저득 우선", "부르지 않은 판은 종류를 쓰지 않는다"
    assert announce_head(None, None, "high") == "높은 수"
    assert announce_head(LINK, "all", "high") == LINK + " · 전원 · 높은 수"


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


def test_finish_round_prefers_uncalled_held():
    items = [item(19019, held=True, call="main"), item(19019, held=True)]
    assert finish_round(items, {"item": LINK, "winner": ME}, ME)
    assert items[0]["held"] is True and items[1].get("held") is None, \
        "채팅 판(기록 없음)에서 이기면 아직 부른 판이 없는 보관 템을 푼다: 부른 템은 앞 판 승자 몫(ResolveHeld)"


def test_finish_round_once():
    items = [item(19019, held=True), item(19019, held=True)]
    r = {"item": LINK, "winner": ME}
    assert finish_round(items, r, ME) and not finish_round(items, r, ME), "공지와 새 판이 겹쳐도 한 번만"
    assert items[1]["held"] is True


def test_redo_discards_result():
    items = [item(19019, held=True)]
    records = []
    r = {"item": LINK, "winner": ME, "record": items[0], "source": "pick", "kind": "main", "test": False,
         "explicit": True, "records": records}
    again = redo(r)
    assert not finish_round(items, r, ME) and items[0]["held"] is True, "[새 판]으로 버린 판은 마무리하지 않는다"
    assert again["record"] is items[0] and again["source"] == "pick" and again.get("resolved") is None
    assert again["explicit"] is True and again["records"] is records, "부른 판인지와 그 판의 기록을 이어 간다"


def test_set_kind_call_picked_record():
    first, second = item(19019), item(19019, manual=False)
    picked = {"item": LINK, "record": second, "source": "pick", "kind": "main"}
    assert set_kind_call(picked, "off", [first, second], ME) == [second]
    assert second["call"] == "off" and second.get("manual") is None, "고른 기록에 부른 판, 손으로 정한 값은 지움"
    assert first.get("call") is None and picked["kind"] == "off" and picked["explicit"] is True


def test_set_kind_call_chat_round_remembers_record():
    first, second = item(19019, held=True), item(19019)
    chat = {"item": LINK, "kind": "main"}
    assert set_kind_call(chat, "all", [first, second], ME) == [first], "채팅 판은 MarkTarget(보관 먼저)"
    assert chat["record"] is first and first["call"] == "all", "붙인 기록을 판이 기억한다"
    first["held"], second["held"] = None, True        # 이제 MarkTarget은 다른 기록을 고르겠지만
    assert set_kind_call(chat, "main", [first, second], ME) == [first] and first["call"] == "main"
    assert second.get("call") is None, "판 종류를 다시 바꾸면 처음 붙인 그 기록이 바뀐다"
    assert set_kind_call({"item": None, "kind": "main"}, "off", [first], ME) == [], "템을 모르는 판"


def test_set_kind_call_corpse_round_records():
    given = item(19019, "Jiho", call="main")
    corpse = {"item": LINK, "kind": "main", "source": "corpse", "records": [given]}
    bag = item(19019)
    assert set_kind_call(corpse, "off", [given, bag], ME) == [given], "시체 판은 그 판 동안 기록된 템"
    assert given["call"] == "off" and bag.get("call") is None, "넘긴 뒤 종류를 바꿔도 받은 사람 기록이 따라간다"
    assert set_kind_call({"item": LINK, "kind": "main", "source": "corpse"}, "off", [bag], ME) == []


def test_kind_only_from_my_lines():
    line = "[주사위] " + LINK + " 부특 굴려 주세요"
    assert chat_kind(line, True, False) == "off"
    assert chat_kind(line, False, False) is None, "남이 쓴 '부특도 돼요?' 같은 줄로 판 종류를 바꾸지 않는다"
    assert chat_kind(line, True, True) is None, "애드온이 올린 줄(부르는 글, 결과 공지)이 돌아온 것"


def test_was_sent():
    assert plain_line("[주사위] " + LINK + " 주특") == "[주사위] [에테르 칼날] 주특", "링크는 보이는 이름만 남는다"
    sent = [{"plain": plain_line("[주사위] " + LINK + " 주특만 굴려 주세요 (저득 우선)"), "at": 100}]
    echo = "[주사위] |cffa335ee|Hitem:19019::::::::58:::::|h[에테르 칼날]|h|r 주특만 굴려 주세요 (저득 우선)"
    assert was_sent(sent, echo, 103), "링크 칸이 달라도 보이는 글이 같으면 내가 올린 줄"
    assert not was_sent(sent, echo, 111), "10초가 지나면 아니다"
    assert not was_sent(sent, "[주사위] " + LINK + " 전원 굴려 주세요", 103), "글이 다르면 아니다"
    head = announce_head(LINK, "main", "need")
    assert was_sent([{"plain": plain_line(head), "at": 100}], head, 140 - 30), "결과 공지 첫 줄도"
    cn = "|cnIQ4:|Hitem:19019::::::::60:::::|h[에테르 칼날]|h|r"
    assert plain_line("[주사위] " + cn + " 주특") == "[주사위] [에테르 칼날] 주특", "포에버 링크 색(|cnIQ4:)도 걷는다"
    assert was_sent(sent, "[주사위] " + cn + " 주특만 굴려 주세요 (저득 우선)", 103), "색 형식이 달라도 같은 줄"


def test_chat_call_opens_round():
    assert chat_call(None, LINK, "main", 100, False) == "new", "판이 없으면 바로 연다"
    assert chat_call({"item": OTHER, "rolls": 3, "last": 95, "kind": "main", "started": 90}, LINK, "all", 100,
                     False) == "new", "다른 템"
    assert chat_call({"item": LINK, "rolls": 0, "last": 10, "kind": "main", "started": 10, "test": True}, LINK,
                     "main", 100, False) == "new", "지난 테스트 판"
    assert chat_call(None, LINK, None, 100, False) is None, "종류 말이 없으면 판은 첫 굴림 때 열린다"
    assert chat_call(None, LINK, "main", 100, True) is None, "테스트 중에는 채팅으로 실제 판을 열지 않는다"


def test_chat_call_same_item():
    called = {"item": LINK, "rolls": 0, "last": 99, "kind": "main", "started": 99}
    assert chat_call(called, LINK, "main", 100, False) == "adjust", "같은 템을 다시 부름(아직 아무도 안 굴림)"
    assert chat_call(called, LINK, "off", 100, False) == "adjust", "종류만 맞춘다"
    assert chat_call(dict(called, last=10, started=10), LINK, "main", 100, False) == "adjust", "굴림이 없으면 오래돼도"
    rolling = {"item": LINK, "rolls": 4, "last": 90, "kind": "main", "started": 80, "explicit": True}
    assert chat_call(rolling, LINK, "main", 100, False) == "keep", "같은 종류로 다시 올려 재촉: 굴림을 버리지 않는다"
    assert chat_call(rolling, LINK, "off", 100, False) == "new", "굴림이 있는데 종류가 다르면 새 판"
    assert chat_call(dict(rolling, last=60), LINK, "main", 100, False) == "keep", \
        "끝난 판에 같은 종류 줄(손으로 쓴 결과 줄 등)도 판을 바꾸지 않는다. 다시 굴리면 첫 굴림이 새 판을 연다"
    assert chat_call(dict(rolling, last=60), LINK, "off", 100, False) == "new"
    assert chat_call(dict(rolling, closed=True), LINK, "off", 100, False) == "new", "닫힌 판(지난 판)을 다른 종류로"
    assert chat_call(dict(called, closed=True), LINK, "main", 100, False) == "new"
    assert chat_call(dict(called, locked=True), LINK, "off", 100, False) == "new", \
        "잠긴 판(내가 다른 템을 올린 뒤)을 다시 부르면 새 판: 지난 판의 기록은 그대로"
    uncalled = dict(rolling, explicit=False)   # 종류 말 없이 링크만 올리고 굴리기 시작한 판
    assert chat_call(uncalled, LINK, "main", 100, False) == "adjust", \
        "굴리는 중인 부르지 않은 판에 처음 종류를 붙인다(굴림은 그대로)"
    assert chat_call(uncalled, LINK, "off", 100, False) == "adjust"
    assert chat_call(dict(uncalled, last=60), LINK, "main", 100, False) == "new", "끝난 부르지 않은 판이면 새 판"


def test_chat_call_adopts_late_item():
    early = {"item": None, "rolls": 2, "last": 99, "kind": "main", "started": 95}
    assert chat_call(early, LINK, "all", 100, False) == "adopt", "굴림이 먼저 오고 템 링크가 15초 안에 올라옴"
    assert chat_call(dict(early, started=80), LINK, "all", 100, False) == "new", "15초가 지남"


def test_link_effect():
    r = {"item": LINK, "rolls": 2, "started": 0}
    assert link_effect(r, OTHER, False, False, 100) == "close", "굴리는 중에 다른 템 링크가 올라오면 닫는다(다음 굴림은 새 판)"
    assert link_effect(r, OTHER, True, False, 100) == "close"
    empty = dict(r, rolls=0)
    assert link_effect(empty, OTHER, True, False, 100) == "lock", \
        "아무도 안 굴린 판은 내 링크에 잠그기만 한다(설계 4-2): 굴림은 그 판으로 간다(코드 검토 뒤)"
    assert link_effect(empty, OTHER, False, False, 100) is None, "남의 링크는 굴림이 있을 때만"
    assert link_effect(r, LINK, True, False, 100) is None, "같은 템"
    assert link_effect(r, OTHER, True, True, 100) is None and link_effect(empty, OTHER, True, True, 100) is None, \
        "애드온이 올린 줄(늦게 돌아온 결과 공지)로는 닫거나 잠그지 않는다"
    early = {"item": None, "rolls": 2, "started": 95}
    assert link_effect(early, LINK, False, False, 100) == "adopt", "굴림이 먼저 오고 15초 안에 올라온 링크는 그 판의 템"
    assert link_effect(dict(early, started=80), LINK, False, False, 100) == "close", "15초가 지나면 템 없는 판을 닫는다"
    assert link_effect(dict(r, test=True), OTHER, True, False, 100) is None, "테스트 판은 채팅으로 바꾸지 않는다"
    assert link_effect(None, OTHER, True, False, 100) is None


def test_chat_call_keeps_decided_rounds():
    decided = {"item": LINK, "rolls": 3, "last": 50, "kind": "main", "started": 40, "explicit": True, "records": []}
    assert chat_call(dict(decided, locked=True), LINK, "main", 100, False) == "keep", \
        "잠긴 판에 같은 종류 줄(손으로 쓴 결과 줄)이 와도 승자를 둔다(코드 검토 N2)"
    assert chat_call(dict(decided, closed=True), LINK, "main", 100, False) == "keep"
    assert chat_call(dict(decided, records=[{"id": 19019}]), LINK, "main", 100, False) == "new", \
        "넘긴 뒤의 같은 종류 줄은 또 나온 같은 템의 부름: 새 판(지난 판의 승자를 물려받지 않게, N3)"
    empty_locked = dict(decided, rolls=0, locked=True)
    assert chat_call(empty_locked, LINK, "main", 100, False) == "adjust", "아무도 안 굴린 잠긴 판을 같은 종류로 재촉"
    assert chat_call(empty_locked, LINK, "off", 100, False) == "new", "종류가 다르면 새 판"
    assert chat_call(dict(decided, explicit=False, locked=True), LINK, "main", 100, False) == "new", \
        "굴림이 있는 잠긴 판에는 종류를 붙이지 않고 새 판"
    assert chat_call(dict(decided, announced=True), LINK, "main", 100, False) == "new", \
        "[결과 공지]를 한 판 뒤의 같은 종류 줄은 같은 템 두 번째 부름: 새 판(굴림이 지난 판의 다시 굴림으로 가지 않게)"
    traded = dict(decided, record={"id": 19019, "owner": "Jiho", "sale": {"who": "Jiho"}})
    assert chat_call(traded, LINK, "main", 100, False) == "new", "판의 템을 거래로 넘긴 뒤의 같은 종류 줄도 새 판"
    assert chat_call(dict(decided, record={"id": 19019, "owner": ME}), LINK, "main", 100, False) == "keep", \
        "아직 내 가방에 있는 템이면 같은 판"


def test_adjust_round():
    empty = {"kind": "main", "explicit": True, "rolls": 0, "last": 10}
    assert not adjust_round(empty, "main", 100) and empty["last"] == 100, "같은 종류로 재촉: 기다리는 시간만 다시"
    rolling = {"kind": "main", "explicit": False, "rolls": 3, "last": 90}
    assert adjust_round(rolling, "main", 100) and rolling["last"] == 90 and rolling["explicit"], \
        "굴리는 중인 판: 마지막 굴림 때는 그대로, 종류만 붙인다"
    assert adjust_round(dict(empty), "off", 100), "종류가 다르면 붙인다"
    locked = dict(empty, locked=True)
    adjust_round(locked, "main", 100)
    assert not locked.get("locked"), "잠긴 판을 같은 종류로 다시 부르면 다시 지금 판: 종류 버튼이 풀린다"


def test_carry_from():
    x1 = {"id": 19019, "owner": ME}
    r = {"item": LINK, "test": False, "source": None, "record": x1, "records": [], "winner": None}
    assert carry_from(r, LINK, ME, False) == {"record": x1}, \
        "같은 템을 다른 종류로 다시 부름: 그 기록을 이어 고친다(MarkTarget은 이미 부른 템을 고르지 않는다, N1)"
    assert carry_from(dict(r, source="corpse", record=None), LINK, ME, False) == {"source": "corpse"}, \
        "시체 판은 시체 판으로: 늦은 굴림이 여는 판도 내 기록을 건드리지 않는다(N4)"
    assert carry_from(dict(r, source="pick"), LINK, ME, False) == {"source": "pick", "record": x1}
    assert carry_from(r, OTHER, ME, False) == {}, "다른 템"
    assert carry_from(r, LINK, ME, True) == {}, "테스트 판과 섞지 않는다"
    assert carry_from(None, LINK, ME, False) == {}
    assert carry_from(dict(r, record=dict(x1, owner="Jiho")), LINK, ME, False) == {}, "넘긴 기록은 잇지 않는다"
    assert carry_from(dict(r, record=dict(x1, sale={"who": "Bram"})), LINK, ME, False) == {}, "판 기록이 있는 템도"
    assert carry_from(dict(r, records=[{"id": 19019}]), LINK, ME, False) == {}, "그 판에서 넘긴 템이 있으면"
    assert carry_from(dict(r, winner=ME), LINK, ME, False) == {}, "내가 이긴 판의 내 템은 내 몫"
    assert carry_from(dict(r, winner="Jiho"), LINK, ME, False) == {"record": x1}, \
        "보관이 아닌 템(5인 기록 등)은 승자가 있어도 잇는다: 종류를 바꿔 다시 부른 것"
    held = dict(x1, held=True)
    assert carry_from(dict(r, winner="Jiho", record=held), LINK, ME, False) == {}, \
        "승자가 정해진 판의 보관 템은 그 승자 몫: 같은 템을 또 부르면 다음 템(MarkTarget이 안 부른 보관 템을 고른다)"
    assert carry_from(dict(r, record=held), LINK, ME, False) == {"record": held}, "승자가 없으면 보관 템도 잇는다"
    given = dict(r, source="corpse", record=None, records=[{"id": 19019, "owner": "Jiho"}])
    assert carry_from(given, LINK, ME, False) == {}, \
        "이미 나눈 시체 판의 출처는 잇지 않는다: 같은 템을 또 부르면 내 가방의 템(세 번째 코드 검토 M2)"


def test_fresh_call():
    old = {"last": 90}
    mine = {"kind": "main", "at": 100}
    assert fresh_call(old, mine), "판이 둔(keep) 내 줄: 지난 판 마지막 굴림 뒤에 다시 부름. 첫 굴림이 연 판에 붙인다"
    assert not fresh_call(old, dict(mine, at=80)), \
        "지난 판의 부름이면 늦은 굴림: 다음 보관 템에 부른 판을 붙이지 않는다(세 번째 코드 검토 M1)"
    assert not fresh_call(old, dict(mine, sent=True)), "돌아온 줄(부르는 글, 결과 공지)도 늦은 굴림"
    assert not fresh_call(old, dict(mine, kind=None)) and not fresh_call(old, None), "종류 말이 없는 링크"
    assert fresh_call(None, mine), "판이 없으면 그 줄의 부름"


def test_two_copies_with_late_roll():
    """세 번째 코드 검토 M1의 연쇄: 같은 템 둘(보관). 첫 템을 주특으로 부르고 Jiho 승자, [결과 공지]. 마지막 굴림
    40초 뒤 늦은 굴림이 새 판을 연다(lastItem은 돌아온 공지 줄). 그 뒤 둘째 템을 부특으로 부른다."""
    x1, x2 = item(19019, held=True), item(19019, held=True)
    items = [x1, x2]
    first = {"item": LINK, "kind": "main", "rolls": 0, "last": 0, "started": 0, "records": []}
    set_kind_call(first, "main", items, ME)
    assert first["record"] is x1 and x1["call"] == "main"
    first.update(rolls=3, last=10, winner="Jiho", announced=True)
    echo = {"kind": "main", "at": 12, "sent": True}
    late = dict({"item": LINK, "kind": "main", "explicit": True, "rolls": 1, "last": 50, "started": 50,
                 "records": [], "winner": "Bram"}, **carry_from(first, LINK, ME, False))
    if fresh_call(first, echo):
        set_kind_call(late, "main", items, ME)
    assert x2.get("call") is None, "늦은 굴림이 연 판은 둘째 템에 부른 판을 붙이지 않는다"
    assert chat_call(late, LINK, "off", 60, False) == "new"
    second = dict({"item": LINK, "kind": "off", "rolls": 0, "last": 60, "started": 60, "records": []},
                  **carry_from(late, LINK, ME, False))
    set_kind_call(second, "off", items, ME)
    assert x1["call"] == "main" and x2["call"] == "off", "첫 템은 Jiho의 주특 그대로, 둘째 템이 부특"


def test_last_item_kind():
    line = "[주사위] " + LINK + " 부특 굴려 주세요"
    called = {"item": LINK, "kind": "off", "explicit": True}
    assert last_item_kind(called, LINK, line, True, False) == "off", "내가 쓴 줄은 종류 말"
    assert last_item_kind(None, LINK, line, False, False) is None, "남의 줄"
    assert last_item_kind(called, LINK, "[주사위] " + LINK + " · 주특 · 저득 우선", True, True) == "off", \
        "돌아온 줄은 글 대신 그 템 판의 종류: 늦은 굴림이 여는 새 판도 부른 판으로"
    assert last_item_kind(dict(called, explicit=False), LINK, line, True, True) is None
    assert last_item_kind(called, OTHER, line, True, True) is None, "다른 템"
    assert last_item_kind(None, LINK, line, True, True) is None
    assert last_item_kind(called, LINK, line, False, True) is None, "남의 줄은 돌아온 줄이 아니다(sent는 내 줄만)"


def test_round_fresh():
    called = {"item": LINK, "rolls": 0, "last": 100, "kind": "off"}
    assert not round_fresh(called, 145, False), "부른 판은 아무도 안 굴렸으면 60초까지 기다린다"
    assert round_fresh(called, 161, False), "60초가 지나면 새 판"
    rolling = dict(called, rolls=3)
    assert not round_fresh(rolling, 129, False)
    assert round_fresh(rolling, 131, False), "굴림이 있으면 마지막 굴림 뒤 30초"
    assert round_fresh(None, 100, False) and round_fresh(dict(called, closed=True), 101, False), "판 없음, 닫힌 판"
    assert round_fresh(called, 101, True), "테스트 여부가 다르면 새 판"
    assert round_state(called, 145) == "waiting" and round_state(called, 161) == "done", \
        "창의 상태 줄도 빈 판은 60초까지 '굴림 기다리는 중'(AddRoll과 같은 시간)"
    assert round_state(rolling, 129) == "rolling" and round_state(rolling, 131) == "done"
    assert round_state(dict(rolling, closed=True), 100) == "done", "닫힌 판은 끝"


def test_rematch_only():
    a, b, c = {"key": "가"}, {"key": "나"}, {"key": "다"}
    assert rematch_only({}, None, [a, b], []) == {"가", "나"}, "동수 탈락을 끈 판의 동점자"
    assert rematch_only({}, None, None, [a, b, c]) == {"가", "나", "다"}, "모두 동수 탈락"
    assert rematch_only({"only": {"가", "나"}}, None, None, []) == {"가", "나"}, "아무도 안 굴렸으면 지난 제한 그대로"
    assert rematch_only({"only": {"가", "나"}}, a, None, []) is None, "승자가 있는 판에서 [새 판]이면 누구나"
    assert rematch_only({}, None, None, []) is None


def test_same_item_by_id():
    other = "|cffa335ee|Hitem:19019::::::::58:::::|h[에테르 칼날]|h|r"
    assert same_item(LINK, other), "레벨 칸이 달라도 같은 템"
    assert not same_item(LINK, "|cffa335ee|Hitem:7::::::::60:::::|h[가]|h|r") and not same_item(None, LINK)


def test_my_items_order():
    items = [item(1, held=True), item(2), item(3, "Jiho"), item(4, held=True), item(5, sale={"who": "Bram"}),
             item(6)]
    assert [it["id"] for it in my_items(items, ME)] == [4, 1, 6, 2], "보관 먼저 새것부터, 그다음 나머지 새것부터"


def test_round_for_past_rounds():
    a = {"item": LINK, "test": False, "kind": "main", "explicit": True, "winnerKey": "Jiho", "records": [],
         "last": 100}
    b = {"item": OTHER, "test": False, "kind": "main", "explicit": True, "records": []}
    got = round_for(b, 19019, False, past=[a], now=200)
    assert got["kind"] == "main" and got["winner"] == "Jiho" and got["explicit"], "넘기기 전에 다음 템을 불러도 찾는다"
    assert got["records"] is a["records"]
    assert round_for(b, 19019, False, past=[a], now=100 + 301) is None, "5분이 지난 판은 보지 않는다"
    newer = dict(a, kind="off", winnerKey="Bram", last=150)
    assert round_for(b, 19019, False, past=[newer, a], now=200)["kind"] == "off", "새것부터"
    assert round_for(dict(b, item=LINK, kind="all"), 19019, False, past=[a], now=200)["kind"] == "all", "지금 판이 먼저"
    assert round_for(b, 19019, True, past=[a], now=200) is None, "테스트 판과 섞지 않는다"
    given = dict(a, records=[{"id": 19019}])
    assert round_for(b, 19019, False, past=[given], now=200) is None, \
        "이미 기록된(넘긴) 지난 판은 다음에 나온 같은 템에 쓰지 않는다(코드 검토 뒤)"
    assert round_for(b, 19019, False, past=[dict(a, record={"id": 19019})], now=200) is None, \
        "고른 기록이 있는 지난 판도: 그 템은 이미 기록에 있다"


def test_round_for():
    records = []
    r = {"item": LINK, "test": False, "kind": "off", "winner": "Jiho", "explicit": True, "records": records}
    got = round_for(r, 19019, False)
    assert got["kind"] == "off" and got["winner"] == "Jiho" and got["explicit"] is True and got["records"] is records
    assert round_for(dict(r, explicit=None), 19019, False)["explicit"] is False, "종류 말 없이 연 판"
    assert round_for(r, 7, False) is None, "다른 템"
    assert round_for(r, 19019, True) is None, "테스트 판과 실제 기록은 섞지 않는다"
    assert round_for(None, 19019, False) is None and round_for(dict(r, item=None), 19019, False) is None
    mine = dict(r, winner=ME, records=[{"id": 19019, "owner": ME}])
    assert round_for(mine, 19019, False)["winner"] is None, \
        "이 판에서 이미 템을 받은 승자는 또 나온 같은 템의 승자가 아니다: 내가 먹으면 보관(코드 검토 N3)"
    assert round_for(dict(mine, records=[{"id": 19019, "owner": "Bram"}]), 19019, False)["winner"] == ME
    assert round_for(dict(r, winner=ME, record={"id": 19019, "owner": ME}), 19019, False)["winner"] is None, \
        "고른 판·채팅 판에서 이긴 내 몫은 판의 기록(record): 그 뒤에 얻은 같은 템은 보관"
    given = dict(r, winner="Jiho", record={"id": 19019, "owner": "Jiho", "sale": {"who": "Jiho"}})
    assert round_for(given, 19019, False)["winner"] is None, "거래로 받은 승자도"
    assert round_for(dict(r, record={"id": 19019, "owner": ME}), 19019, False)["winner"] == "Jiho"



def test_remember_link():
    links = []
    for number in range(1, 11):
        remember_link(links, f"|Hitem:{number}::|h[{number}]|h")
    assert [link_id(link) for link in links] == list(range(10, 2, -1)), "새것부터 8개"
    remember_link(links, "|cff0070dd|Hitem:5:::::|h[5]|h|r")
    ids = [link_id(link) for link in links]
    assert ids[0] == 5 and ids.count(5) == 1 and len(ids) == 8, "같은 템은 맨 앞으로 옮겨 하나만"


def test_can_change_item():
    r = {"item": LINK, "kind": "main", "explicit": True, "records": [], "rolls": []}
    assert can_change_item(r, ME)
    assert can_change_item(dict(r, item=None), ME), "템 없는 판도 정할 수 있다"
    for flags in ({"closed": True}, {"locked": True}, {"resolved": True}, {"announced": True},
                  {"records": [item(1, "Jiho")]}):
        assert not can_change_item(dict(r, **flags), ME), flags
    assert not can_change_item(dict(r, record=item(19019, "Jiho")), ME), "거래로 넘긴 템"
    assert not can_change_item(None, ME)


def test_change_item_chat_round():
    wrong, right = item(7), item(19019)
    r = {"item": OTHER, "kind": "off", "explicit": True, "records": [], "rolls": [{"key": "Jiho"}]}
    set_kind_call(r, "off", [wrong, right], ME)          # 채팅으로 부른 판: 잘못 잡힌 템 기록에 부른 판
    assert r["record"] is wrong and wrong["call"] == "off" and r["marked"] is wrong
    last = {"link": OTHER, "at": 0}
    assert change_item(r, LINK, None, [wrong, right], ME, last)
    assert r["item"] == LINK and r["rolls"] == [{"key": "Jiho"}] and r["kind"] == "off", "굴림과 종류는 그대로"
    assert wrong["call"] is None and right["call"] == "off" and r["record"] is right, "부른 판이 새 템 기록으로"
    assert r["marked"] is right, "새 템 기록을 이 판이 부른 기록으로 적는다"
    assert last["link"] == LINK, "마지막 링크도 새 템"
    assert not change_item(r, LINK, None, [wrong, right], ME), "같은 템 링크는 그대로"
    assert not change_item(r, OTHER, None, [wrong, right], ME, target={"item": LINK}), "메뉴를 연 뒤 새 판이면 안 한다"


def test_change_item_restores_before():
    wrong = item(7, manual=True)
    r = {"item": OTHER, "kind": "main", "explicit": True, "records": [], "rolls": []}
    set_kind_call(r, "main", [wrong], ME)
    assert wrong["manual"] is None, "부르면 손으로 정한 값이 지워진다"
    set_kind_call(r, "off", [wrong], ME)                 # 종류 버튼: 같은 기록, 처음 값은 그대로
    assert change_item(r, LINK, None, [wrong], ME)
    assert wrong["manual"] is True and wrong["call"] is None, "부르기 전 값으로 되살린다"


def test_change_item_after_late_roll_keeps_past_call():
    # 코드 검토 뒤: "전원 [X]"로 부른 판 A를 Jiho가 이기고, 30초 뒤 늦은 굴림이 같은 템 판 B를 열었다(CarryFrom).
    mine = item(7)
    a = {"item": OTHER, "kind": "all", "explicit": True, "records": [], "rolls": [], "test": False}
    set_kind_call(a, "all", [mine], ME)
    a["winner"] = "Jiho"
    b = dict(carry_from(a, OTHER, ME, False), item=OTHER, kind="all", explicit=True, records=[], rolls=[])
    assert b["record"] is mine and "marked" not in b, "승자 있는 판의 부른 판은 이어 받지 않는다"
    assert change_item(b, LINK, None, [mine, item(19019)], ME)
    assert mine["call"] == "all", "앞 판이 붙인 부른 판은 둔다"
    c = {"item": OTHER, "kind": "main", "explicit": True, "records": [], "rolls": [], "test": False}
    other = item(7)
    set_kind_call(c, "main", [other], ME)
    carried = carry_from(c, OTHER, ME, False)
    assert carried["marked"] is other and carried["markedBefore"] == call_state(item(7)), "승자 없는 판은 이어 받는다"
    assert redo(c)["marked"] is other, "[새 판]도 이어 받는다"


def test_change_item_in_carried_round_restores():
    # 두 번째 검토 뒤: 승자 없이 끝난 채팅 판 A("부특")를 늦은 굴림 판 B가 이어 받았다. B는 남이 같은 템을 다시
    # 링크해 부르지 않은 판(종류 "main")이다. B의 템을 바꾸면 A가 붙인 부른 판을 처음 값으로 되살린다.
    wrong = item(7, manual=False)
    a = {"item": OTHER, "kind": "off", "explicit": True, "records": [], "rolls": [], "test": False}
    set_kind_call(a, "off", [wrong], ME)
    b = dict(carry_from(a, OTHER, ME, False), item=OTHER, kind="main", explicit=False, records=[], rolls=[])
    assert b["marked"] is wrong and b["markedCall"] == "off"
    assert change_item(b, LINK, None, [wrong, item(19019)], ME)
    assert wrong["call"] is None and wrong["manual"] is False, "판 종류가 달라도 A의 부른 판을 되살린다"
    assert b.get("marked") is None and b["record"] is None, "부르지 않은 판은 새 템에 붙이지 않는다"
    again = item(7)
    r = dict(redo(dict(a, record=again, marked=again, markedBefore=call_state(again), markedCall="off")),
             rolls=[], resolved=False)
    calls.set_call(again, "off")
    assert change_item(r, LINK, None, [again], ME) and again["call"] is None, "[새 판]에서 바꿔도 되살린다"


def test_change_item_keeps_later_hand_edit():
    # 두 번째 검토 뒤: 부른 뒤 본 창에서 1득·0득을 손으로 바꿨으면 그 값이 이긴다(마지막에 한 것이 이긴다).
    wrong = item(7)
    r = {"item": OTHER, "kind": "main", "explicit": True, "records": [], "rolls": []}
    set_kind_call(r, "main", [wrong], ME)
    wrong["manual"] = False                              # view.ToggleCount: 0득으로
    assert change_item(r, LINK, None, [wrong, item(19019)], ME)
    assert wrong["call"] == "main" and wrong["manual"] is False, "손으로 바꾼 값은 두고"
    assert r.get("marked") is not wrong, "표시만 새 템으로 옮긴다"


def test_change_item_keeps_other_calls():
    prior = item(7, call="main")
    r = {"item": OTHER, "kind": "off", "explicit": True, "record": prior, "records": [], "rolls": []}
    assert change_item(r, LINK, None, [prior], ME)
    assert prior["call"] == "main", "이 판이 붙인 값이 아니면 지우지 않는다"


def test_change_item_pick_and_uncalled():
    held = item(19019, held=True)
    r = {"item": None, "kind": "main", "explicit": False, "records": [], "rolls": []}
    assert change_item(r, LINK, held, [held], ME)
    assert r["record"] is held and r["source"] == "pick" and held.get("call") is None, "부르지 않은 판은 표시 없이"
    again = item(19019, held=True)
    assert change_item(r, LINK, again, [held, again], ME) and r["record"] is again, "같은 템의 다른 기록"
    corpse = {"item": OTHER, "kind": "all", "explicit": True, "source": "corpse", "records": [], "rolls": []}
    mine = item(19019)
    assert change_item(corpse, LINK, None, [mine], ME)
    assert corpse["source"] == "corpse" and corpse["record"] is None and mine.get("call") is None, \
        "시체 판은 링크로 바꿔도 시체 판(가방 템을 고치지 않는다)"


def test_item_change_wiring():
    rolls = (HERE.parents[1] / "addons" / "LootCount" / "Rolls.lua").read_text(encoding="utf-8")
    chat = rolls[rolls.index("local function OnGroupChat("):rolls.index('local events = CreateFrame("Frame")')]
    assert chat.index("RememberLink(link)") < chat.index("local now = GetTime()"), "링크마다 최근 링크에 넣는다"
    click = rolls[rolls.index('ui.item:SetScript("OnClick"'):]
    click = click[:click.index("    end)")]
    assert 'IsModifiedClick("CHATLINK")' in click and "OpenItemMenu(self)" in click, "Shift+클릭은 링크, 그냥 누르면 메뉴"
    change = rolls[rolls.index("local function ChangeItem("):rolls.index("local function OpenItemMenu(")]
    for needle in ("round ~= target", "CanChangeItem()", "round.marked == old", "old.call == round.markedCall",
                   "old.manual == nil and old.noCount == nil", "old.offspec == nil", "if untouched and ns.RestoreCall",
                   "ns.RestoreCall(old, round.markedBefore)", "MarkRound()", 'round.source = "pick"',
                   "lastItem.link = link"):
        assert needle in change, needle
    menu = rolls[rolls.index("local function OpenItemMenu("):rolls.index("local function OpenModeMenu(")]
    assert "CanChangeItem()" in menu and "local target = round" in menu and menu.count(", target)") == 2
    mark = rolls[rolls.index("local function MarkRound("):rolls.index("local function SetKind(")]
    assert mark.count(", round.kind)") >= 2 and mark.count("NoteMark(") == 2, "MarkRound가 기록, 전 값, 종류를 적는다"
    assert "NoteMark(item, ns.SetCall(item, kind), kind)" in rolls, "[부르기]도 적는다"
    assert "markedBefore = round.markedBefore, markedCall = round.markedCall })" in rolls, "[새 판]이 이어 받는다"
    assert "markedCall = from.markedCall" in rolls, "NewRound가 이어 받는다"
    assert "from.markedCall = round.marked, round.markedBefore, round.markedCall" in rolls, "CarryFrom이 이어 받는다"
    lua = (HERE.parents[1] / "addons" / "LootCount" / "LootCount.lua").read_text(encoding="utf-8")
    assert "ns.RestoreCall = function(item, before)" in lua and "return target, before" in lua


if __name__ == "__main__":
    testkit.main(globals())
