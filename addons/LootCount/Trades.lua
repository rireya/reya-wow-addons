-- Loot Ledger · 거래 기록: 그 판 사람과 한 거래(주고받은 골드와 템)를 그 판 기록(session.trades)에 남기고,
-- 거래 뒤 내 채팅창에 한 줄 띄운다. 골팟 정산을 위한 것으로, 리테일 T-Raid가 하던 일을 옮겨 온다
-- (설계: docs\plans\2026-11-23-trade-settlement-design.md).
-- 읽기: TRADE_SHOW로 거래를 열고, 칸·골드가 바뀔 때마다 내용을 찍어 둔다. 창이 닫히면 칸이 비기 때문이다.
-- 완료: UI_INFO_MESSAGE의 거래 완료 문구(ERR_TRADE_COMPLETE). 리테일 T-Raid 기록을 보면 이 문구는
-- TRADE_CLOSED 두 번 뒤에 온다. 그래서 닫힌 거래는 2초 동안 문구를 기다린다. 문구를 못 받아도 둘 다
-- 수락했고 내 골드가 그만큼 바뀌었으면 끝난 거래로 본다(포에버용 Mastercraft도 둘 다 수락을 완료로 본다).
-- 붙이기: 지금 기록(db.session)에 있는 사람과, 기록의 마지막 활동 뒤 4시간 안에 한 거래만 붙인다.
-- 지난 판 정산 거래(늦게 낸 골드, 분배금, 지난 판 템 넘기기)는 지난 기록에 붙인다(PickRecord).
-- 다른 거래(마을에서 물·빵 등)는 남기지 않는다.
-- 숨김 값(issecretvalue)은 비워 두고, 무엇이 어떻게 읽혔는지 LootCountDB.tradeReads에 센다(포에버 확인용).
-- LootCount.lua가 ns로 내보낸 함수를 쓴다.
-- In-game text: English by default, Korean on a koKR client.
local _, ns = ...
local L = ns.L

local MAX_TRADES = 300                -- 한 기록에 남기는 거래(넘치면 오래된 것부터 버린다)
local SLOTS = 6                       -- 주고받는 칸(7번은 "거래하지 않음" 마법부여 칸)
local CLOSE_WAIT = 2                  -- 창이 닫힌 뒤 완료 문구를 기다리는 초
-- 거래가 끝나지 않는 실패 문구(가방 가득 등). 이 문구 뒤에는 다시 수락해야 끝난다.
local TRADE_ERRORS = {
    "ERR_TRADE_BAG_FULL", "ERR_TRADE_MAX_COUNT_EXCEEDED",
    "ERR_TRADE_TARGET_BAG_FULL", "ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED",
}
local TRADE_API = {
    "GetTradePlayerItemLink", "GetTradeTargetItemLink", "GetTradePlayerItemInfo",
    "GetTradeTargetItemInfo", "GetPlayerTradeMoney", "GetTargetTradeMoney",
}

local EN = {
    TR_NOTICE = "Trade: %s",
    TR_GOT = "got %s",
    TR_GAVE = "gave %s",
    TR_GOLD = "%sg",
    TR_SILVER = "%ds",
    TR_COPPER = "%dc",
    TR_ITEM_COUNT = "%s x%d",
    TR_NONE = "No trades in this record.",
    TR_LIST_HEAD = "%s: %d trades",
    TR_LIST_TOTAL = "Total: got %s · gave %s",
    TR_EXCLUDED = "(left out of the payout)",
    TR_MOVED = "record moved",
    TR_PREVIOUS = "written to the previous record (%s)",
    TR_TEST_API_YES = "Trade window reads: available",
    TR_TEST_API_NO = "Trade window reads: missing %s",
    TR_TEST_RESULT = "Trades: %d recorded, %d skipped (not in this record), %d items moved",
    TR_TEST_STRANGER = "Passerby",
    HELP_TRADES = "List the trades in the record shown",
}
local KO = {
    TR_NOTICE = "거래: %s",
    TR_GOT = "받음 %s",
    TR_GAVE = "줌 %s",
    TR_GOLD = "%s골드",
    TR_SILVER = "%d실버",
    TR_COPPER = "%d코퍼",
    TR_ITEM_COUNT = "%s x%d",
    TR_NONE = "이 기록에 거래가 없습니다.",
    TR_LIST_HEAD = "%s: 거래 %d건",
    TR_LIST_TOTAL = "합계: 받음 %s · 줌 %s",
    TR_EXCLUDED = "(정산에서 뺌)",
    TR_MOVED = "기록 옮김",
    TR_PREVIOUS = "지난 기록(%s)에 적음",
    TR_TEST_API_YES = "거래창 읽기: 있음",
    TR_TEST_API_NO = "거래창 읽기: 없음 (%s)",
    TR_TEST_RESULT = "거래: %d건 기록, %d건 건너뜀 (기록에 없는 사람), 템 옮김 %d건",
    TR_TEST_STRANGER = "지나가는사람",
    HELP_TRADES = "보고 있는 기록의 거래 보기",
}
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo

local pending                         -- 열려 있는 거래
local waiting                         -- 닫힌 뒤 완료 문구를 기다리는 거래

-- 포에버에서 무엇이 어떻게 읽히는지 센다(저장 파일의 tradeReads에서 본다).
local function Count(key)
    local db = ns.GetDB()
    if db then
        db.tradeReads = db.tradeReads or {}
        db.tradeReads[key] = (db.tradeReads[key] or 0) + 1
    end
end

-- 숨김 값이면 nil.
local function Read(value)
    if issecretvalue and issecretvalue(value) then
        Count("secret")
        return nil
    end
    return value
end

-- 게임 문구가 key(ERR_TRADE_COMPLETE 등)인가. 문구 이름을 못 얻으면 글을 게임 문구와 비교한다.
local function MessageIs(messageType, text, key)
    messageType = Read(messageType)
    if GetGameMessageInfo and type(messageType) == "number" then
        local ok, name = pcall(GetGameMessageInfo, messageType)
        if ok and Read(name) == key then
            return true
        end
    end
    text = Read(text)
    local expected = _G[key]
    return type(text) == "string" and type(expected) == "string" and text == expected
end

-------------------------------------------------------------------------------
-- 금액과 한 줄 글
-------------------------------------------------------------------------------
local function Commas(number)
    local text = tostring(number):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (text:gsub("^,", ""))
end

-- "1,234골드 56실버": 0이 아닌 단위만 쓴다(포에버는 금액이 작아서 실버까지 센다).
local function Money(copper)
    copper = math.floor(tonumber(copper) or 0)
    local gold, silver, rest = math.floor(copper / 10000), math.floor(copper / 100) % 100, copper % 100
    local parts = {}
    if gold > 0 then
        table.insert(parts, L.TR_GOLD:format(Commas(gold)))
    end
    if silver > 0 then
        table.insert(parts, L.TR_SILVER:format(silver))
    end
    if rest > 0 then
        table.insert(parts, L.TR_COPPER:format(rest))
    end
    if #parts == 0 then
        return L.TR_GOLD:format("0")
    end
    return table.concat(parts, " ")
end

local function SideText(copper, items)
    local parts = {}
    if copper > 0 then
        table.insert(parts, Money(copper))
    end
    for _, item in ipairs(items or {}) do
        table.insert(parts, item.count > 1 and L.TR_ITEM_COUNT:format(item.link, item.count) or item.link)
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

-- 받은 것·준 것: { "받음 500골드", "줌 [템]" }
local function Sides(entry)
    local parts = {}
    local got = SideText(entry.got or 0, entry.gotItems)
    local gave = SideText(entry.gave or 0, entry.gaveItems)
    if got then
        table.insert(parts, L.TR_GOT:format(got))
    end
    if gave then
        table.insert(parts, L.TR_GAVE:format(gave))
    end
    return parts
end

-- 채팅창·목록 한 줄: "만두 · 받음 500골드 · 줌 [템]"(템을 기록에서 옮겼으면 끝에 " · 기록 옮김")
local function TradeText(session, entry)
    local member = session.members and session.members[entry.who]
    local out = { ns.ColoredName(member or { name = entry.name }, entry.who) }
    for _, part in ipairs(Sides(entry)) do
        table.insert(out, part)
    end
    if entry.moved then
        table.insert(out, L.TR_MOVED)
    end
    return table.concat(out, " · ")
end

-------------------------------------------------------------------------------
-- 기록에 붙이기
-------------------------------------------------------------------------------
-- 이 기록에 붙일 거래인가: 그 기록에 있는 사람과, 기록의 마지막 활동 뒤 4시간 안에 한 거래.
local function CanAttach(session, key)
    if not session then
        return false, "noRecord"
    end
    if not key then
        return false, "noName"
    end
    if not (session.members and session.members[key]) then
        return false, "notMember"
    end
    if time() - (session.lastActive or 0) > ns.STALE_SECONDS then
        return false, "stale"
    end
    return true
end

local function ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- 거래로 넘긴 템을 기록에서도 옮긴다(2026-11-23 개편 3단계). 골팟은 모두 포기하고 공장이 다 가져간 뒤
-- 경매해서 거래로 넘기고, 주팟은 실수로 가져간 템을 주인에게 넘긴다. 내가 준 템은 상대 몫으로, 상대가
-- 준 템은 내 몫으로. 그 기록에 준 사람 몫으로 있는 같은 템(아이디)만, 오래된 것부터 거래 칸 하나에 하나씩.
-- 본 창 우클릭 "다른 사람에게 옮기기"처럼 주인을 바꾸고, 내가 준 템에는 판 기록을 적는다(본 창 골팟 화면):
-- item.sale = { at, who(산 사람), gold(그 거래에서 받은 골드), seq(거래 순번), first(그 거래의 첫 템), count(첫 템에만:
-- 같이 판 수) }. 돌려받은 템은 판 기록을 지운다(다시 안 판 템). 옮긴 수를 돌려준다.
-- 2026-12-03 공격대 지원(공장 보관, 코드 검토 뒤): 준 템은 보관인 기록을 먼저 옮긴다(나눌 템을 넘긴 것이다. 같은
-- 템을 내가 이겨서 하나 갖고 있어도 그 기록은 남는다). 보관을 지우고 받은 사람의 선입과 맞춘다(LootCount.lua
-- MatchClaim). 받은 템은 공격대 기록에서 나눌 템(wasHeld)이었으면 다시 보관한다(잘못 넘겨 돌려받은 템).
-- 모의 시험: tests/LootCount/test_raid_count.py (move_items)
local function MoveItems(session, entry, seq)
    local moved, sale = 0, nil
    local db = ns.GetDB()
    local rehold = session.kind == "raid" and not (db and db.holdAsLooter == false)
    local function Pick(id, owner, preferHeld)
        local first
        for _, item in ipairs(session.items or {}) do
            if id and item.id == id and item.owner == owner then
                if not preferHeld or item.held then
                    return item
                end
                first = first or item
            end
        end
        return first
    end
    local function Move(items, from, to, selling)
        for _, traded in ipairs(items or {}) do
            local item = Pick(ItemID(traded.link), from, selling)
            if item then
                item.owner = to
                moved = moved + 1
                if selling then
                    item.held = nil
                    item.sale = { at = entry.at, who = to, gold = entry.got or 0, seq = seq,
                        first = sale == nil or nil }
                    sale = sale or item.sale
                    sale.count = (sale.count or 0) + 1
                    if ns.MatchClaim then
                        ns.MatchClaim(session, item)
                    end
                else
                    item.sale = nil
                    item.held = (rehold and item.wasHeld) or nil
                end
            end
        end
    end
    if entry.by and entry.who and entry.by ~= entry.who then
        Move(entry.gaveItems, entry.by, entry.who, true)
        Move(entry.gotItems, entry.who, entry.by, false)
    end
    return moved
end

-- 이 기록에 거래로 옮길 템이 있는지(내가 준 템이 내 몫으로, 받은 템이 상대 몫으로). 바꾸지 않고 보기만 한다.
local function HasTradedItem(session, trade, me, key)
    for _, side in ipairs({ { trade.gaveItems, me }, { trade.gotItems, key } }) do
        for _, traded in ipairs(side[1] or {}) do
            local id = ItemID(traded.link)
            for _, item in ipairs(session.items or {}) do
                if id and item.id == id and item.owner == side[2] then
                    return true
                end
            end
        end
    end
    return false
end

-- 그 사람이 이 기록에서 산 템 값을 아직 안 냈는지: 골드 없이 넘긴 템이 있고, 그 사람에게서 받은 골드가 없다
-- (본 창 골팟 화면의 빨간 "미납?"과 같은 기준, LootCount.lua view.BoardPrice·view.GoldInfo).
local function OwesGold(session, key)
    for _, entry in ipairs(session.trades or {}) do
        if entry.who == key and not entry.excluded and (entry.got or 0) > 0 then
            return false
        end
    end
    for _, item in ipairs(session.items or {}) do
        local sale = item.sale
        if sale and sale.first and sale.who == key and (sale.gold or 0) == 0 then
            return true
        end
    end
    return false
end

-- 거래를 붙일 기록과, 그것이 지난 기록인지(코드 검토 뒤 2026-12-07). 모집 중에 쓰는 판이 생기면서 지난 판을 정산하는
-- 중에 새 판이 시작될 수 있다(마을에서 새 그룹이 모이거나 "새 판 시작"). 그래서 지난 기록도 본다: 이전 기록 중 던전에
-- 다녀왔고(map 있음) 4시간 안이며 상대가 그 판 사람인 가장 최근 기록. 그 기록에 붙이는 거래는 이렇다.
--   지금 기록에 못 붙이는 거래(새 그룹에 없는 사람이 늦게 낸 골드)
--   지금 기록에 없는 템을 지난 기록에서 옮기는 거래(보관한 템을 넘김)
--   골드만 오간 거래 중: 지금 기록이 던전 전 판인데 내가 준 골드(던전 전 판에는 나눌 골드가 없으니 지난 판 분배금),
--   지난 기록에서 산 템 값을 안 낸 사람이 준 골드(그 값. 지금 기록에도 안 낸 값이 있으면 지금 기록)
-- 그 밖에 두 판 다 있는 사람과의 거래(모집 중 선입 골드 등)는 지금 기록이다.
-- 모의 시험: tests/LootCount/test_recruit_record.py (pick_record)
local function PickRecord(db, trade)
    local current = db and db.session
    local key = ns.KeyOf(trade.name)
    local previous
    for _, record in ipairs(db and db.history or {}) do
        if record.map ~= nil and CanAttach(record, key) then
            previous = record
            break
        end
    end
    if not previous then
        return current, false
    end
    if not CanAttach(current, key) then
        return previous, true
    end
    local me = ns.KeyOf(UnitName("player"))
    if not HasTradedItem(current, trade, me, key) and HasTradedItem(previous, trade, me, key) then
        return previous, true
    end
    if #trade.gaveItems == 0 and #trade.gotItems == 0 then
        if current.map == nil and trade.gave > 0 and trade.got == 0 then
            return previous, true
        end
        if trade.got > 0 and trade.gave == 0 and OwesGold(previous, key) and not OwesGold(current, key) then
            return previous, true
        end
    end
    return current, false
end

local function Attach(session, trade, via, previous)
    local key = ns.KeyOf(trade.name)
    local ok, why = CanAttach(session, key)
    if not ok then
        return false, why
    end
    local entry = {
        at = time(), who = key, name = trade.name, by = ns.KeyOf(UnitName("player")),
        got = trade.got, gave = trade.gave,
        gotItems = #trade.gotItems > 0 and trade.gotItems or nil,
        gaveItems = #trade.gaveItems > 0 and trade.gaveItems or nil,
        via = via,
    }
    session.trades = session.trades or {}
    table.insert(session.trades, entry)
    while #session.trades > MAX_TRADES do
        table.remove(session.trades, 1)
    end
    local moved = MoveItems(session, entry, #session.trades)
    entry.moved = moved > 0 and moved or nil
    local db = ns.GetDB()
    if not (db and db.tradeNotify == false) then
        local text = TradeText(session, entry)
        if previous then
            text = text .. " · " .. L.TR_PREVIOUS:format(session.mapName or L.beforeDungeon)
        end
        ns.Say(L.TR_NOTICE:format(text))
    end
    if ns.RefreshPayout then
        ns.RefreshPayout()            -- Payout.lua의 정산 창이 열려 있으면 바로 보이게
    end
    if entry.moved and ns.Refresh then
        ns.Refresh()                  -- 본 창에서도 템 주인이 바로 바뀌어 보이게
    end
    return true, moved
end

local function Record(trade, via)
    if trade.got == 0 and trade.gave == 0 and #trade.gotItems == 0 and #trade.gaveItems == 0 then
        Count("empty")
        return
    end
    local db = ns.GetDB()
    local session, previous = PickRecord(db, trade)
    local ok, why = Attach(session, trade, via, previous)
    Count(ok and (previous and "attachedPrevious" or "attached") or why)
end

-------------------------------------------------------------------------------
-- 거래창 읽기
-------------------------------------------------------------------------------
-- 거래 상대: UnitName("NPC")의 첫 값(포에버는 성을 둘째 값으로 준다). 못 읽으면 거래창 이름 칸.
local function PartnerName()
    local ok, name = pcall(UnitName, "NPC")
    name = ok and Read(name) or nil
    if type(name) ~= "string" or name == "" then
        local label = TradeFrameRecipientNameText
        name = label and Read(label:GetText()) or nil
    end
    if type(name) ~= "string" or name == "" then
        return nil
    end
    return name
end

-- 한쪽의 칸(1~6)과 골드. 숨김 값은 비운다.
local function ReadSide(linkOf, infoOf, moneyOf)
    local items = {}
    for slot = 1, SLOTS do
        local okLink, link = pcall(linkOf, slot)
        link = okLink and Read(link) or nil
        if type(link) == "string" and link ~= "" then
            local okInfo, _, _, count = pcall(infoOf, slot)
            count = okInfo and Read(count) or nil
            table.insert(items, { link = link, count = type(count) == "number" and count > 0 and count or 1 })
        end
    end
    local okMoney, copper = pcall(moneyOf)
    copper = okMoney and Read(copper) or nil
    return items, type(copper) == "number" and copper or 0
end

-- 열린 거래의 내용을 찍어 둔다(닫힌 뒤에는 칸이 비므로 건드리지 않는다).
local function Snapshot()
    local trade = pending
    if not trade then
        return
    end
    trade.gaveItems, trade.gave = ReadSide(GetTradePlayerItemLink, GetTradePlayerItemInfo, GetPlayerTradeMoney)
    trade.gotItems, trade.got = ReadSide(GetTradeTargetItemLink, GetTradeTargetItemInfo, GetTargetTradeMoney)
    trade.name = trade.name or PartnerName()
    trade.money = Read(GetMoney())
end

local function Drop(trade)
    trade.finished = true
    if pending == trade then
        pending = nil
    end
    if waiting == trade then
        waiting = nil
    end
end

local function Finish(trade, via)
    if trade.finished then
        return
    end
    Drop(trade)
    Count(via == "msg" and "doneMsg" or "doneAccept")
    Record(trade, via)
end

-- 골드가 오간 거래면 내 골드가 그만큼 바뀌었는가(완료 문구 없이 끝났다고 볼 때만 쓴다).
local function MoneyMoved(trade)
    if trade.got == 0 and trade.gave == 0 then
        return true
    end
    local now = Read(GetMoney())
    return type(now) == "number" and type(trade.money) == "number" and now == trade.money + trade.got - trade.gave
end

-- 닫힌 거래를 완료 문구 없이 정한다: 둘 다 수락했고 골드가 맞게 바뀌었으면 끝난 거래다.
local function Settle(trade)
    if trade.finished then
        return
    end
    if trade.accepted and MoneyMoved(trade) then
        Finish(trade, "accept")
    else
        Count(trade.accepted and "noMoney" or "gone")
        Drop(trade)
    end
end

local function Open()
    if waiting then
        Settle(waiting)               -- 연달아 거래: 앞 거래를 지금 정한다
    end
    if pending then
        Drop(pending)
    end
    pending = { name = PartnerName(), got = 0, gave = 0, gotItems = {}, gaveItems = {} }
    Count("show")
    Snapshot()
end

local function OnAccept(mine, theirs)
    if not pending then
        return
    end
    Snapshot()
    mine, theirs = Read(mine), Read(theirs)
    pending.mine = mine == 1
    pending.accepted = mine == 1 and theirs == 1
    if pending.accepted then
        Count("bothAccepted")
    end
end

-- 완료·취소 문구. 보통 닫힘 두 번 뒤에 오므로 기다리는 거래가 먼저다. 열린 거래에는 내가 수락한 적이
-- 있을 때만 붙인다(앞 거래의 늦은 문구가 새 거래를 끝내지 않게).
local function OnInfo(messageType, text)
    local trade = waiting or (pending and pending.mine and pending) or nil
    if not trade then
        return
    end
    if MessageIs(messageType, text, "ERR_TRADE_COMPLETE") then
        Finish(trade, "msg")
    elseif MessageIs(messageType, text, "ERR_TRADE_CANCELLED") then
        Count("cancel")
        Drop(trade)
    end
end

local function OnError(messageType, text)
    local trade = pending or waiting
    if not trade then
        return
    end
    for _, key in ipairs(TRADE_ERRORS) do
        if MessageIs(messageType, text, key) then
            Count("error")
            trade.accepted = false
            return
        end
    end
end

local function OnClosed()
    local trade = pending
    if not trade then
        return                        -- 닫힘은 두 번 온다
    end
    pending = nil
    if waiting then
        Settle(waiting)
    end
    waiting = trade
    C_Timer.After(CLOSE_WAIT, function()
        if waiting == trade then
            Settle(trade)
        end
    end)
end

local events = CreateFrame("Frame")
for _, event in ipairs({
    "TRADE_SHOW", "TRADE_CLOSED", "TRADE_ACCEPT_UPDATE", "TRADE_MONEY_CHANGED", "PLAYER_TRADE_MONEY",
    "TRADE_PLAYER_ITEM_CHANGED", "TRADE_TARGET_ITEM_CHANGED", "UI_INFO_MESSAGE", "UI_ERROR_MESSAGE",
}) do
    pcall(events.RegisterEvent, events, event)   -- 이 클라이언트에 없는 이벤트가 있어도 나머지는 등록한다
end
events:SetScript("OnEvent", function(_, event, ...)
    if not ns.GetDB() then
        return
    end
    if event == "TRADE_SHOW" then
        Open()
    elseif event == "TRADE_CLOSED" then
        OnClosed()
    elseif event == "TRADE_ACCEPT_UPDATE" then
        OnAccept(...)
    elseif event == "UI_INFO_MESSAGE" then
        OnInfo(...)
    elseif event == "UI_ERROR_MESSAGE" then
        OnError(...)
    else
        Snapshot()                    -- 칸·골드가 바뀜
    end
end)

-------------------------------------------------------------------------------
-- LootCount.lua와 잇는 곳
-------------------------------------------------------------------------------
-- /득 거래: 본 창에서 보고 있는 기록의 거래를 시간순으로 찍고, 받은·준 합계를 찍는다.
-- 정산 창에서 뺀 거래(excluded)는 표시만 하고 합계에 넣지 않는다.
local function ListTrades()
    local session = ns.ViewedSession and ns.ViewedSession()
    local trades = session and session.trades
    if not trades or #trades == 0 then
        ns.Say(L.TR_NONE)
        return
    end
    ns.Say(L.TR_LIST_HEAD:format(session.mapName or L.beforeDungeon, #trades))
    local got, gave = 0, 0
    for _, entry in ipairs(trades) do
        local line = "    " .. date("%H:%M", entry.at) .. "  " .. TradeText(session, entry)
        if entry.excluded then
            line = line .. "  |cff8f8f8f" .. L.TR_EXCLUDED .. "|r"
        else
            got, gave = got + (entry.got or 0), gave + (entry.gave or 0)
        end
        print(line)
    end
    print("    " .. L.TR_LIST_TOTAL:format(Money(got), Money(gave)))
end

ns.TradeMoney = Money                 -- Payout.lua(정산 창)가 같은 금액 글을 쓴다
ns.TradeSides = function(entry)       -- 본 창 골팟 툴팁: "받음 500골드 · 줌 [템]"(이름 없이)
    return table.concat(Sides(entry), " · ")
end

-- /득 테스트: 거래창 읽기 함수가 있는지 알리고, 테스트 기록에 가짜 거래 4건을 실제와 같은 길(Attach)로
-- 넣는다. 기록에 없는 사람과 한 1건은 건너뛰어야 한다. 테스트 거래는 tradeReads에 세지 않는다.
ns.onTest = ns.onTest or {}
table.insert(ns.onTest, function(session, Pick)
    local missing = {}
    for _, name in ipairs(TRADE_API) do
        if type(_G[name]) ~= "function" then
            table.insert(missing, name)
        end
    end
    print("    " .. (#missing == 0 and L.TR_TEST_API_YES or L.TR_TEST_API_NO:format(table.concat(missing, ", "))))
    local members = ns.TEST_MEMBERS
    if not (members and members[4]) then
        return
    end
    -- 골팟처럼: 공장(나)이 가져간 템 다섯을 기록에 더하고(전리품 줄 없이 바로) 거래로 판다. 판 템, 두 개 묶음,
    -- 골드를 따로 낸 사람, 골드 없이 받은 사람(미납?)이 본 창 골팟 화면(템 기준)에 모두 나오게 한다.
    -- 바람은 템을 받지 않아 주팟 화면의 무득(노란 칸)으로 남는다.
    local me = ns.KeyOf(UnitName("player"))
    local function Items(...)
        local list = {}
        for _, index in ipairs({ ... }) do
            local link = Pick and Pick(index)
            if link then
                local id, _, _, _, icon = GetItemInfoInstant(link)
                local _, _, quality = GetItemInfo(link)
                session.items = session.items or {}
                table.insert(session.items, {
                    id = id, link = link, owner = me, at = time(), icon = icon, quality = quality, via = "test",
                })
                table.insert(list, { link = link, count = 1 })
            end
        end
        return #list > 0 and list or nil
    end
    local cases = {
        { name = members[1].name, got = 500 * 10000, gaveItems = Items(6) },           -- 판매
        { name = members[2].name, got = 1200 * 10000 + 50 * 100 },                    -- 골드만 먼저
        { name = members[4].name, gave = 375 * 10000 },                               -- 분배 지급
        { name = L.TR_TEST_STRANGER, got = 10 * 10000 },                              -- 기록에 없는 사람: 건너뜀
        { name = members[1].name, got = 1000 * 10000, gaveItems = Items(7, 8) },       -- 두 개 묶음
        { name = members[2].name, gaveItems = Items(9) },                             -- 템만(골드는 따로 냄)
        { name = members[3].name, gaveItems = Items(10) },                            -- 템만, 골드 없음: 미납?
    }
    session.trades = {}
    local added, skipped, moved = 0, 0, 0
    for _, case in ipairs(cases) do
        local trade = {
            name = case.name, got = case.got or 0, gave = case.gave or 0,
            gotItems = {}, gaveItems = case.gaveItems or {},
        }
        local ok, count = Attach(session, trade, "test")
        if ok then
            added = added + 1
            moved = moved + (count or 0)
        else
            skipped = skipped + 1
        end
    end
    print("    " .. L.TR_TEST_RESULT:format(added, skipped, moved))
end)

ns.slash = ns.slash or {}
ns.slash["거래"] = ListTrades
ns.slash.trades = ListTrades
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 거래", en = "/lootledger trades", key = "HELP_TRADES" })
