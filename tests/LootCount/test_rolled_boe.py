# 2026-12-08 10인 공격대 중 사용자: "전리품 주사위에서는 엠버시어의 정령의 건틀릿을 차비로 득했는데, 득 장부에는
# 기록이 안되어 있어". 정령의 건틀릿(16672)은 착귀라 view.Recordable이 뺐다(획귀만, 공장이 나눈 착귀만 예외).
# 사용자가 고른 것: "득 포함은 안시키지만 표기는 해야 할 것 같아", 이미 빠진 템은 "채워 넣기".
# 주사위로 이긴 희귀 이상 착귀는 기록에 넣고(boe) 득으로는 세지 않는다(흐린 아이콘, "착" 배지). 누르면 1득.
# 이미 빠진 템은 이번 기록의 전리품 주사위 판(session.rolls, 승자 있음)에서 한 번 채운다(view.FillRolledBoe).
"""Mirrors for show-only rolled BoE items and the one-time fill from loot-roll records."""
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))
import testkit  # noqa: E402
import test_count_by_call as calls  # noqa: E402

LUA = (HERE.parents[1] / "addons" / "LootCount" / "LootCount.lua").read_text(encoding="utf-8")
BOP, BOE, QUEST = calls.BOP, calls.BOE, calls.CLASS_QUEST
FILL_MATCH_SECONDS = 300      # 같은 판으로 보는 기록과 판 끝 시간의 차이


def insert_by_time(items, record):
    """view.InsertByTime: 시간 순서 자리에 넣는다(채운 템이 그 판 때의 자리에 보이게)."""
    for index, it in enumerate(items):
        if (it.get("at") or 0) > record["at"]:
            items.insert(index, record)
            return
    items.append(record)


def fill_rolled_boe(session, info):
    """view.FillRolledBoe: 기록마다 한 번(boeFilled). 승자가 있는 전리품 주사위 판 가운데 표시할 착귀(rolled_boe)이고,
    같은 템·같은 사람의 기록이 그 판 시간 근처(5분)에 없으면 넣는다. info[id] = (귀속, 등급, 분류)."""
    if session.get("boeFilled"):
        return []
    session["boeFilled"] = True
    added = []
    for drop in session.get("rolls") or []:
        winner, link, id_ = drop.get("winner"), drop.get("link"), drop.get("id")
        if not (winner and link and id_):
            continue
        bind, quality, class_id = info[id_]
        if not calls.rolled_boe(bind, quality, class_id, "won"):
            continue
        at = drop.get("doneAt") or drop.get("at")
        if any(it["id"] == id_ and it["owner"] == winner and abs((it.get("at") or 0) - at) <= FILL_MATCH_SECONDS
               for it in session["items"]):
            continue
        record = {"id": id_, "link": link, "owner": winner, "at": at, "quality": quality, "via": "won", "boe": True,
                  "filled": True}
        if session.get("kind") == "raid":
            record["raid"] = True
        insert_by_time(session["items"], record)
        added.append(record)
    return added


def test_rolled_boe_rule():
    assert calls.rolled_boe(BOE, 3, 4, "won") and calls.rolled_boe(BOE, 4, 2, "won"), "주사위로 이긴 희귀·영웅 착귀"
    assert not calls.rolled_boe(BOE, 2, 4, "won"), "고급(초록) 착귀는 표시도 안 한다(쓰레기 줄이 넘치지 않게)"
    assert not calls.rolled_boe(BOE, 3, 4, "loot"), "주사위 없이 주운 착귀는 아니다"
    assert not calls.rolled_boe(BOP, 3, 4, "won") and not calls.rolled_boe(BOE, 3, QUEST, "won")
    assert not calls.rolled_boe(BOE, None, 4, "won"), "등급을 모르면 아니다"


def test_boe_is_shown_not_counted():
    it = calls.item(16672, "Jiho", boe=True, raid=True)
    s = {}
    assert not calls.counts(it, s) and calls.no_count_reason(it, s) == "boe" and calls.badge(it, True) == "착"
    assert calls.toggle_count(it, s) is True and calls.counts(it, s), "누르면 1득(틀리면 누른다)"
    assert calls.no_count_reason(it, s) is None and calls.badge(it, True) == "차", "1득이면 착 배지 없이 차비"
    assert calls.badge(calls.item(1, "Jiho", boe=True, excluded=True), False) == "선", "선입이 먼저"


def test_fill_rolled_boe():
    gauntlets = "|cff0070dd|Hitem:16672::::::::60:::::|h[정령의 건틀릿]|h|r"
    info = {16672: (BOE, 3, 4), 12345: (BOP, 3, 4), 11111: (BOE, 2, 4)}
    early = {"id": 777, "owner": "Arden", "at": 1000}
    late = {"id": 778, "owner": "Arden", "at": 3000}
    session = {"kind": "raid", "items": [early, late], "rolls": [
        {"id": 16672, "link": gauntlets, "winner": "Jiho", "at": 1900, "doneAt": 2000},
        {"id": 12345, "link": "bop", "winner": "Jiho", "doneAt": 2100},          # 획귀는 원래 기록된다
        {"id": 11111, "link": "green", "winner": "Jiho", "doneAt": 2200},        # 고급 착귀는 아니다
        {"id": 16672, "link": gauntlets, "doneAt": 2300},                         # 승자 없음
    ]}
    added = fill_rolled_boe(session, info)
    assert len(added) == 1 and added[0]["owner"] == "Jiho" and added[0]["boe"] and added[0]["raid"]
    assert session["items"].index(added[0]) == 1, "그 판 시간 자리(앞 기록과 뒤 기록 사이)"
    assert fill_rolled_boe(session, info) == [], "기록마다 한 번"
    session["boeFilled"] = None
    assert fill_rolled_boe(session, info) == [], "이미 있으면(같은 판 근처) 다시 넣지 않는다"
    again = {"kind": "party", "items": [], "rolls": [
        {"id": 16672, "link": gauntlets, "winner": "Jiho", "doneAt": 2000},
        {"id": 16672, "link": gauntlets, "winner": "Jiho", "doneAt": 9000}]}
    both = fill_rolled_boe(again, info)
    assert len(both) == 2 and "raid" not in both[0], "같은 사람이 같은 착귀를 두 판 이기면 둘 다"


def test_lua_wiring():
    add = LUA[LUA.index("local function AddLoot("):LUA.index("-- 실제 전리품 줄:")]
    assert add.index("FindPair(session, id, key, via)") < add.index("view.Recordable("), \
        "주사위 줄과 짝은 먼저 맞춘다(착귀의 획득 줄이 이긴 줄과 짝이 되게)"
    assert "view.RolledBoe(bindType, quality, classID, via)" in add and "boe = boe or nil" in add
    auto = LUA[LUA.index("function view.AutoCounts("):LUA.index("function view.CountsUnheld(")]
    assert "item.boe" in auto
    reason = LUA[LUA.index("function view.NoCountReason("):LUA.index("view.REASON_TIPS = {")]
    assert reason.index('return "recipe"') < reason.index('return "boe"')
    assert 'boe = { "tipBoe"' in LUA and '{ flag = "boe", badge = "badgeBoe", tag = "tagBoe"' in LUA
    marks = LUA[LUA.index("view.MARKS = {"):LUA.index("function view.Mark(")]
    assert marks.index('"recipe"') < marks.index('"boe"') < marks.index('"held"'), "선 > 도 > 착 > 보"
    assert "view.BOE_MIN_QUALITY = 3" in LUA
    fill = LUA[LUA.index("function view.FillRolledBoe("):]
    fill = fill[:fill.index("\nend\n")]
    for needle in ("session.boeFilled", "view.RolledBoe(bindType, quality, classID, \"won\")", "view.InsertByTime(",
                   "FILL_MATCH_SECONDS", "ContinueOnItemLoad"):
        assert needle in fill, needle
    enter = LUA[LUA.index('elseif event == "PLAYER_ENTERING_WORLD"'):LUA.index('elseif event == "GROUP_ROSTER_UPDATE"')]
    assert "view.FillRolledBoe(db.session)" in enter, "접속·/reload 뒤 한 번 채운다"
    for key in ("badgeBoe", "tagBoe", "tipBoe", "reasonWord_boe", "noticeBoeFilled"):
        assert LUA.count("    " + key + " = ") == 2, key + " (EN, KO)"


if __name__ == "__main__":
    testkit.main(globals())
