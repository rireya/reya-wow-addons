"""모집 중에 쓰는 판 모의(2026-12-07, 사용자 요청 "흐름상 이미 파티 하고 모집할 때 작성해야 하거든?"):
addons/LootCount/LootCount.lua의 view.StartOnForm, view.Attachable, view.IsEmptyRecord, view.KeepRecord,
view.SameGroup, view.PruneDeparted와 StartSession, CheckInstance, view.SettleGroup, view.OnGroupChanged의 갈래,
addons/LootCount/Trades.lua의 CanAttach, HasTradedItem, OwesGold, PickRecord(지난 판 정산 거래)를 같은 차례로 흉내 낸다.
설계: docs/LootCount/plans/2026-12-07-recruit-record-design.md. 이름은 모두 지어낸 것이다."""
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

LUA = REPO / "addons" / "LootCount" / "LootCount.lua"
TRADES = REPO / "addons" / "LootCount" / "Trades.lua"
STALE = 4 * 60 * 60          # STALE_SECONDS
SETTLE = 10                  # view.SETTLE_SECONDS


# --- LootCount.lua와 같은 갈래 ---
def start_on_form(settled, can, same, complete):
    """view.StartOnForm: 혼자 → 그룹일 때 새 판을 시작할지. 로딩 직후 10초 안에는 이름을 다 읽었고 던전 전 판이
    다른 그룹의 것일 때만."""
    if settled:
        return not (can and same)
    return can and complete and not same


def attachable(session, now):
    """view.Attachable: 쉰 지 4시간 안의 "던전 전" 판(map 없음)."""
    return session is not None and session["map"] is None and now - session.get("lastActive", 0) <= STALE


def is_empty_record(s):
    """view.IsEmptyRecord: 득, 선입, 거래, 주사위, 골팟 표시, 정산 입력이 없다(명단은 보지 않는다)."""
    return (not s["items"] and not s.get("claims") and not s.get("trades") and not s.get("rolls")
            and s.get("mode") is None and s.get("payout") is None)


def keep_record(old):
    """view.KeepRecord: "던전 전" 판은 비어 있지 않을 때만, 던전 기록은 득이나 사람이 있을 때 이전 기록에 남긴다."""
    if old is None:
        return False
    if old["map"] is None:
        return not is_empty_record(old)
    return bool(old["items"]) or bool(old["members"])


def same_group(s, present, me):
    """view.SameGroup: 판에 나 말고 아무도 없으면(혼자 시작한 판) 같은 그룹, 있으면 그중 한 사람이라도 지금 그룹에 있어야 한다."""
    others = False
    for key in s["members"]:
        if key != me:
            if key in present:
                return True
            others = True
    return not others


def prune_departed(s, present):
    """view.PruneDeparted: 그룹을 떠났고 득·선입·거래가 없는 사람을 명단에서 뺀다."""
    keep = ({i.get("owner") for i in s["items"]} | {c.get("owner") for c in s.get("claims", [])}
            | {t.get("who") for t in s.get("trades", [])})
    for key in list(s["members"]):
        if key not in present and key not in keep:
            del s["members"][key]


def can_attach(s, key, now):
    """Trades.lua CanAttach."""
    if s is None:
        return False, "noRecord"
    if key is None:
        return False, "noName"
    if key not in s["members"]:
        return False, "notMember"
    if now - s.get("lastActive", 0) > STALE:
        return False, "stale"
    return True, None


def has_traded_item(s, trade, me, key):
    """Trades.lua HasTradedItem: 내가 준 템이 내 몫으로, 받은 템이 상대 몫으로 그 기록에 있는지(바꾸지 않는다)."""
    for items, owner in ((trade.get("gaveItems", []), me), (trade.get("gotItems", []), key)):
        for traded in items:
            if any(i["id"] == traded["id"] and i.get("owner") == owner for i in s["items"]):
                return True
    return False


def owes_gold(s, key):
    """Trades.lua OwesGold: 골드 없이 넘긴 템(판 기록 첫 템)이 있고 그 사람에게서 받은 골드가 없다(빼지 않은 거래)."""
    if any(t.get("who") == key and not t.get("excluded") and t.get("got", 0) > 0 for t in s.get("trades", [])):
        return False
    return any(i.get("sale") and i["sale"].get("first") and i["sale"].get("who") == key
               and i["sale"].get("gold", 0) == 0 for i in s["items"])


def pick_record(current, history, trade, me, now):
    """Trades.lua PickRecord: 거래를 붙일 기록과 지난 기록인지. 지난 기록은 던전에 다녀왔고 4시간 안이며 상대가 그 판
    사람인 가장 최근 이전 기록이다."""
    key = trade["who"]
    previous = next((r for r in history if r["map"] is not None and can_attach(r, key, now)[0]), None)
    if previous is None:
        return current, False
    if not can_attach(current, key, now)[0]:
        return previous, True
    if not has_traded_item(current, trade, me, key) and has_traded_item(previous, trade, me, key):
        return previous, True
    if not trade.get("gaveItems") and not trade.get("gotItems"):
        gave, got = trade.get("gave", 0), trade.get("got", 0)
        if current["map"] is None and gave > 0 and got == 0:
            return previous, True
        if got > 0 and gave == 0 and owes_gold(previous, key) and not owes_gold(current, key):
            return previous, True
    return current, False


def record(map_=None, last=0, **extra):
    s = {"map": map_, "lastActive": last, "items": [], "members": {}, "claims": []}
    s.update(extra)
    return s


class World:
    """이벤트 흐름 흉내. clock은 GetTime(로딩 기준), now는 time()."""

    def __init__(self, session=None, in_group=False, roster=("Me",)):
        self.session, self.history, self.next_claims = session, [], []
        self.was, self.settle_at, self.clock, self.now = None, 0, 0, 100000
        self.in_group, self.in_instance, self.map, self.roster = in_group, False, None, list(roster)
        self.complete = True                 # view.GroupKeys 둘째 값: 그룹 이름을 다 읽었는지
        self.said = []

    def update_roster(self, s):
        for key in self.roster:
            s["members"].setdefault(key, {})

    # StartSession
    def start_session(self, map_=None, reason=None):
        old = self.session
        if keep_record(old):
            self.history.insert(0, old)
        self.session = record(map_, self.now)
        self.update_roster(self.session)
        self.said.append(reason or "recordNew")
        self.session["claims"] += self.next_claims       # AttachNextClaims
        self.next_claims = []

    # CheckInstance(던전 안이고 그룹일 때만)
    def check_instance(self):
        if self.map is None or not self.in_group:
            return
        s = self.session
        if s is not None and s["map"] is None and attachable(s, self.now):
            s["map"], s["lastActive"] = self.map, self.now
            self.update_roster(s)
        elif s is None or s["map"] != self.map or self.now - s["lastActive"] > STALE:
            self.start_session(self.map)
        else:
            s["lastActive"] = self.now
            self.update_roster(s)

    # view.SettleGroup(PLAYER_ENTERING_WORLD)
    def settle(self):
        self.was, self.settle_at = self.in_group, self.clock + SETTLE

    # view.OnGroupChanged
    def on_group_changed(self):
        was, self.was = self.was, self.in_group
        if self.in_instance:
            return
        s = self.session
        can = attachable(s, self.now)
        settled = self.clock >= self.settle_at
        if was is False and self.in_group:
            same = can and same_group(s, set(self.roster), "Me")
            if start_on_form(settled, can, same, self.complete):
                self.start_session(None, "recordGroupFormed")
                return
        if self.in_group and can:
            self.update_roster(s)
            if self.complete:
                prune_departed(s, set(self.roster))
            s["lastActive"] = self.now

    # GROUP_ROSTER_UPDATE: CheckInstance → view.OnGroupChanged
    def group_changed(self):
        self.check_instance()
        self.on_group_changed()

    # view.NewRecord(… 메뉴 "새 판 시작")
    def new_record(self):
        self.start_session(None, "recordNew")

    def enter(self, map_):
        """로딩 화면 뒤(PLAYER_ENTERING_WORLD): SettleGroup → CheckInstance."""
        self.map, self.in_instance = map_, True
        self.settle()
        self.check_instance()


def town_after_dungeon():
    """던전을 마치고 마을에 혼자 있다(로딩 화면 지나 10초 넘음)."""
    dungeon = record("D1", 99000, items=[{"id": 1}], members={"Me": {}, "Arden": {}})
    world = World(dungeon)
    world.settle()
    world.clock = 60
    return world, dungeon


# --- 시험 ---
def test_start_on_form():
    assert start_on_form(True, False, False, True), "던전 기록이나 오래된 판이면 새 판"
    assert not start_on_form(True, True, True, True), "같은 그룹의 던전 전 판이면 그 판"
    assert start_on_form(True, True, False, True), "다른 그룹이면 새 판"
    assert not start_on_form(False, False, False, True), "로딩 직후 10초: 던전 기록은 그대로"
    assert not start_on_form(False, True, True, True), "로딩 직후 10초: 같은 그룹(/reload)은 그대로"
    assert start_on_form(False, True, False, True), "로딩 직후 10초라도 다른 그룹이 던전 전 판을 가져가지 않게"
    assert not start_on_form(False, True, False, False), "이름을 다 못 읽었으면 다른 그룹으로 보지 않는다"


def test_attachable():
    now = 100000
    assert attachable(record(None, now - 60), now)
    assert not attachable(record(None, now - STALE - 1), now), "4시간 넘게 쉰 판"
    assert not attachable(record("D1", now), now), "던전 기록"
    assert not attachable(None, now)


def test_keep_record():
    assert not keep_record(record(None, members={"Me": {}, "Arden": {}})), "명단만 있는 던전 전 판은 버린다"
    for extra in ({"claims": [{"id": 5}]}, {"trades": [{}]}, {"rolls": [{}]}, {"mode": "gold"}, {"payout": {}},
                  {"items": [{"id": 1}]}):
        assert keep_record(record(None, **extra)), extra
    assert keep_record(record("D1", members={"Me": {}})) and keep_record(record("D1", items=[{"id": 1}]))
    assert not keep_record(record("D1")) and not keep_record(None), "던전 기록은 예전과 같다"


def test_group_forms_outside_starts_recruit_record():
    world, dungeon = town_after_dungeon()
    world.next_claims = [{"owner": "Bram", "id": 7}]
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    assert s is not dungeon and s["map"] is None and world.said[-1] == "recordGroupFormed"
    assert world.history == [dungeon], "지난 던전 기록은 이전 기록으로"
    assert set(s["members"]) == {"Me", "Bram"} and s["claims"] == [{"owner": "Bram", "id": 7}], "명단, 다음 판 선입"


def test_roster_follows_group_while_recruiting():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    world.now += 600
    world.roster.append("Cato")
    world.group_changed()
    assert world.session is s and "Cato" in s["members"] and s["lastActive"] == world.now, "들어온 사람, 활동 시각"


def test_regroup_keeps_recruit_record():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    s["claims"].append({"owner": "Bram", "id": 9})
    world.in_group = False
    world.group_changed()
    world.in_group = True
    world.group_changed()
    assert world.session is s and len(world.history) == 1, "모집 중 그룹이 깨졌다 다시 모여도 같은 판"
    world.in_group = False
    world.group_changed()
    world.now += STALE + 1
    world.in_group = True
    world.group_changed()
    assert world.session is not s and world.history[0] is s, "4시간 넘게 쉬었으면 새 판, 선입 있는 판은 남긴다"


def test_other_group_starts_new_record():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    s["claims"].append({"owner": "Bram", "id": 9})
    world.in_group = False
    world.group_changed()
    world.in_group, world.roster = True, ["Me", "Cato"]
    world.group_changed()
    assert world.session is not s and world.history[0] is s, "다른 그룹이 모이면 새 판, 선입 있는 판은 남긴다"
    assert set(world.session["members"]) == {"Me", "Cato"}


def test_solo_record_kept_when_group_forms():
    world, dungeon = town_after_dungeon()
    world.new_record()                               # 혼자 "새 판 시작"으로 미리 판을 만들고 골팟 표시
    s = world.session
    s["mode"] = "gold"
    world.in_group, world.roster = True, ["Me", "Cato"]
    world.group_changed()
    assert world.session is s and "Cato" in s["members"], "혼자 시작한 판은 처음 모인 그룹이 쓴다"
    assert world.history == [dungeon]


def test_departed_without_records_leave_roster():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram", "Cato", "Dara"]
    world.group_changed()
    s = world.session
    s["claims"].append({"owner": "Cato", "id": 9})
    s["trades"] = [{"who": "Dara"}]
    world.roster, world.complete = ["Me", "Eda"], False   # 공격대로 바꾸는 중: 이름을 다 못 읽음
    world.group_changed()
    assert set(s["members"]) == {"Me", "Bram", "Cato", "Dara", "Eda"}, "이름을 다 못 읽었으면 빼지 않는다"
    world.complete = True                            # Bram, Cato, Dara가 나가고 Eda가 들어옴
    world.group_changed()
    assert set(s["members"]) == {"Me", "Cato", "Dara", "Eda"}, "아무것도 없이 나간 사람만 빠진다"


def test_stale_record_untouched_while_settling():
    old = record(None, 100000 - STALE - 1, members={"Me": {}}, claims=[{"owner": "Me", "id": 3}])
    world = World(old)
    world.clock = 0
    world.settle()                                   # 로딩 직후: 혼자로 적힘
    world.clock, world.in_group, world.roster = 3, True, ["Me", "Bram"]
    world.group_changed()
    assert world.session is old and old["lastActive"] == 100000 - STALE - 1, "오래된 판의 활동 시각은 그대로"
    assert set(old["members"]) == {"Me"}, "오래된 판의 명단도 그대로"
    world.enter("D2")
    assert world.session is not old and world.history[0] is old, "들어가면 오래된 판에 붙이지 않고 새 판"


def test_other_group_after_loading_screen():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    s["claims"].append({"owner": "Bram", "id": 9})
    world.in_group = False
    world.group_changed()
    world.clock = 500
    world.settle()                                   # 순간이동(로딩 화면) 뒤 바로 다른 그룹 초대를 받음
    world.clock, world.in_group, world.roster = 503, True, ["Me", "Cato"]
    world.group_changed()
    assert world.session is not s and world.history[0] is s, "다른 그룹이 던전 전 판을 가져가지 않는다"
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    world.clock = 500
    world.settle()                                   # /reload: 그룹 정보가 늦게 와서 혼자로 적힘
    world.clock = 503
    world.group_changed()
    assert world.session is s, "같은 그룹이면 그 판"


def test_late_settlement_trades_go_to_previous_record():
    now = 100000
    previous = record("D1", now - 600, members={"Me": {}, "Arden": {}, "Bram": {}},
                      items=[{"id": 11, "owner": "Me"}])
    current = record(None, now, members={"Me": {}, "Bram": {}, "Cato": {}})
    pick = lambda trade: pick_record(current, [previous], trade, "Me", now)  # noqa: E731
    assert pick({"who": "Arden"}) == (previous, True), "새 그룹에 없는 지난 판 사람의 골드"
    assert pick({"who": "Bram", "got": 500}) == (current, False), "두 판 다 있는 사람이 준 골드는 지금 판(선입 골드)"
    assert pick({"who": "Bram", "gave": 900}) == (previous, True), "던전 전 판에서 내가 골드만 주면 지난 판 분배금"
    assert pick({"who": "Bram", "gave": 900, "got": 100}) == (current, False)
    assert pick({"who": "Bram", "gaveItems": [{"id": 11}]}) == (previous, True), "지난 판 템을 넘긴 거래"
    assert pick({"who": "Cato"}) == (current, False)
    assert pick({"who": "Stranger"}) == (current, False), "어느 판 사람도 아니면 예전처럼 안 붙는다"
    current["map"] = "D2"
    assert pick({"who": "Bram", "gave": 900}) == (current, False), "던전 기록이면 내가 준 골드도 지금 판"
    current["items"].append({"id": 11, "owner": "Me"})
    assert pick({"who": "Bram", "gaveItems": [{"id": 11}]}) == (current, False), "지금 판에도 있으면 지금 판"
    previous["lastActive"] = now - STALE - 1
    assert pick({"who": "Arden"}) == (current, False), "4시간 넘은 지난 판에는 붙이지 않는다"
    assert pick_record(None, [record("D1", now, members={"Arden": {}})], {"who": "Arden"}, "Me", now)[1]


def test_late_buyer_and_history_choice():
    now = 100000
    sold = {"id": 12, "owner": "Bram", "sale": {"who": "Bram", "first": True, "gold": 0}}
    dungeon = record("D1", now - 600, members={"Me": {}, "Arden": {}, "Bram": {}}, items=[sold], trades=[])
    current = record(None, now, members={"Me": {}, "Bram": {}})
    assert pick_record(current, [dungeon], {"who": "Bram", "got": 300}, "Me", now) == (dungeon, True), \
        "지난 판 템 값을 안 낸 사람이 골드만 주면 지난 판"
    dungeon["trades"].append({"who": "Bram", "got": 300})
    assert pick_record(current, [dungeon], {"who": "Bram", "got": 50}, "Me", now) == (current, False), "이미 냈으면 지금 판"
    dungeon["trades"][0]["excluded"] = True
    assert pick_record(current, [dungeon], {"who": "Bram", "got": 50}, "Me", now)[1], "정산에서 뺀 거래는 낸 것이 아니다"
    current["items"].append({"id": 13, "owner": "Bram", "sale": {"who": "Bram", "first": True, "gold": 0}})
    assert pick_record(current, [dungeon], {"who": "Bram", "got": 50}, "Me", now) == (current, False), \
        "지금 판에도 안 낸 값이 있으면 지금 판"
    recruit = record(None, now - 60, members={"Me": {}, "Arden": {}}, claims=[{"owner": "Arden", "id": 1}])
    current = record(None, now, members={"Me": {}, "Cato": {}})
    assert pick_record(current, [recruit, dungeon], {"who": "Arden", "got": 100}, "Me", now) == (dungeon, True), \
        "던전에 안 간 이전 기록은 건너뛰고 던전 기록을 본다"


def test_reload_does_not_start_record():
    world, dungeon = town_after_dungeon()
    world.was, world.in_group = None, True
    world.group_changed()
    assert world.session is dungeon, "로딩 뒤 처음 보는 그룹 상태는 시작하지 않는다"
    world, dungeon = town_after_dungeon()
    world.clock = 0
    world.settle()                     # /reload: 그룹 정보가 아직 안 와서 혼자로 적힘
    world.clock, world.in_group = 3, True
    world.group_changed()
    assert world.session is dungeon, "로딩 직후 10초 안의 혼자 → 그룹은 시작하지 않는다"


def test_inside_instance_does_not_start():
    world, dungeon = town_after_dungeon()
    world.map, world.in_instance = "D1", True
    world.in_group = True
    world.group_changed()
    assert world.session is dungeon and world.said == [], "던전 안은 CheckInstance가 이어 쓴다"


def test_enter_dungeon_attaches_recruit_record():
    world, _ = town_after_dungeon()
    world.in_group, world.roster = True, ["Me", "Bram"]
    world.group_changed()
    s = world.session
    world.enter("D2")
    assert world.session is s and s["map"] == "D2", "모집한 판에 던전이 붙는다"
    world, _ = town_after_dungeon()
    world.in_group = True
    world.group_changed()
    old = world.session
    world.now += STALE + 1
    world.enter("D2")
    assert world.session is not old and world.session["map"] == "D2", "오래된 던전 전 판은 새 판으로"
    assert old not in world.history, "명단만 있던 빈 판은 남기지 않는다"


def test_manual_new_record():
    world, dungeon = town_after_dungeon()
    world.in_group, world.was = True, True          # 그룹이 이어진 채로 다음 판 모집
    world.group_changed()
    assert world.session is dungeon, "그룹이 이어지면 자동으로는 시작하지 않는다"
    world.new_record()
    first = world.session
    assert first["map"] is None and world.history == [dungeon]
    world.new_record()
    assert world.session is not first and world.history == [dungeon], "빈 던전 전 판은 이전 기록에 남지 않는다"


def test_lua_wiring():
    text = LUA.read_text(encoding="utf-8")
    handler = text[text.index('events:SetScript("OnEvent"'):]
    enter = handler[handler.index('"PLAYER_ENTERING_WORLD"'):handler.index('"GROUP_ROSTER_UPDATE"')]
    roster = handler[handler.index('"GROUP_ROSTER_UPDATE"'):handler.index('"CHAT_MSG_LOOT"')]
    assert "view.SettleGroup()" in enter
    assert roster.index("CheckInstance()") < roster.index("view.OnGroupChanged()"), "CheckInstance 다음 OnGroupChanged"
    assert "IsInGroup(LE_PARTY_CATEGORY_HOME)" in text, "전장 같은 인스턴스 그룹은 모집이 아니다"
    assert "recordNextDungeon" not in text
    assert re.search(r"if view\.KeepRecord\(old\) then", text), "StartSession이 남길지를 KeepRecord로 정한다"
    assert re.search(r"session\.map == nil and view\.Attachable\(session, ", text), "CheckInstance가 Attachable로 붙인다"
    changed = text[text.index("function view.OnGroupChanged()"):text.index("function view.NewRecord()")]
    assert changed.index("if IsInInstance() then") < changed.index("StartSession("), "인스턴스 안에서는 하지 않는다"
    assert "view.StartOnForm(settled, attachable, same, complete)" in changed, "같은 그룹일 때만 던전 전 판을 다시 쓴다"
    assert "same = attachable and view.SameGroup(session, present, " in changed
    assert changed.index("if complete then") < changed.index("view.PruneDeparted(session, present)"), "다 읽었을 때만 빼기"
    assert "if inGroup and attachable then" in changed, "명단은 붙일 수 있는 던전 전 판만"
    assert "view.PruneDeparted(session, " in changed
    more = text[text.index("function view.OpenMore"):]
    gate = more.index("if not IsInInstance() then")
    assert gate < more.index("L.menuNewRecord") < gate + 120, "새 판 시작은 던전 밖에서만"
    trades = TRADES.read_text(encoding="utf-8")
    record_fn = trades[trades.index("local function Record("):]
    assert "PickRecord(db, trade)" in record_fn, "거래는 PickRecord가 고른 기록에 붙인다"


if __name__ == "__main__":
    testkit.main(globals())
