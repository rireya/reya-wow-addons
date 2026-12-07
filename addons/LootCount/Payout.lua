-- Loot Ledger · 정산: 그 판 거래(Trades.lua가 남긴 session.trades)로 골팟 정산을 한다. 받은 골드와 공대장
-- 지출을 인원으로 나눠 1인당·파티당·나머지를 보여 주고, 파티·공격대 채팅에 짧게 공지한다(리테일 T-Raid의
-- 간략화 브리핑을 옮긴 것).
-- 1인당 = (받은 골드 + 공대장 지출) ÷ 인원(N+1이면 인원 + 1). 골드 단위로 내리고, 1골드도 안 되면 실버 단위.
-- 지급한 골드는 셈에 넣지 않고 따로 보여 준다. 그래서 분배 중에도 1인당이 바뀌지 않는다(T-Raid는 지급을
-- 빼서, 분배를 시작하면 1인당이 줄었다). 파티당은 5명 × 1인당이고, 5로 나누고 남는 자리는 "N명 파티"로 따로.
-- 창은 본 창에서 보고 있는 기록(ns.ViewedSession)을 따라간다. 입력(인원, N+1, 공대장 지출)은 그 기록의
-- session.payout에 둔다. 인원을 비워 두면 지금 기록은 그룹 인원, 지난 기록은 기록에 있는 사람 수로 센다.
-- 거래 우클릭으로 그 거래를 정산에서 뺄 수 있다(trade.excluded, 다시 넣을 수 있음).
-- 설계: docs\plans\2026-11-23-trade-settlement-design.md. LootCount.lua와 Trades.lua가 ns로 내보낸 함수를 쓴다.
-- In-game text: English by default, Korean on a koKR client.
local _, ns = ...
local L = ns.L

local WIDTH = 400
local HEADER = 30
local COLUMNS = 16                    -- 열 이름 줄
local ROW = 18
local MAX_ROWS = 10
local SUMMARY = 112                   -- 합계·입력·셈 칸
local FOOTER = 30
local LIST_TOP = HEADER + COLUMNS
local SUMMARY_TOP = LIST_TOP + MAX_ROWS * ROW + 8
local HEIGHT = SUMMARY_TOP + SUMMARY + FOOTER
local MAX_ICONS = 3                   -- 칸마다 보이는 템 아이콘(넘치면 +N)
local ICON = 14
-- 금액 칸은 아이콘 하나 + "52,500골드 50실버"(약 100px)가 들어가게 120으로 둔다(2002.ttf로 잼).
local COLUMN_X = { time = 10, who = 50, got = 138, gave = 262 }
local COLUMN_WIDTH = { time = 36, who = 84, got = 120, gave = 120 }
local DEFAULT_POSITION = { point = "TOP", relPoint = "TOP", x = 300, y = -180 }

local EN = {
    PO_TITLE = "Payout",
    PO_COL_TIME = "Time",
    PO_COL_WHO = "With",
    PO_COL_GOT = "Got",
    PO_COL_GAVE = "Gave",
    PO_EMPTY = "No trades yet.\nTrades with this record's players show up here.",
    PO_TOTALS = "Got %s · Paid %s",
    PO_SPEND = "Leader spent",
    PO_GOLD_UNIT = "g",
    PO_PEOPLE = "Headcount",
    PO_PEOPLE_UNIT = "",
    PO_PLUS_ONE = "N+1",
    PO_SHARE = "Each %s",
    PO_SHARE_HOW = "(%s ÷ %d)",
    PO_PARTY = "Per party %s (%d parties)",
    PO_PARTY_REST = "%d-player party %s",
    PO_LEFT = "Left over %s",
    PO_NEED_PEOPLE = "Enter the headcount",
    PO_HINT = "Right-click a trade: leave it out",
    PO_ANNOUNCE = "Announce",
    PO_ANNOUNCE_TIP = { "Announce", "Posts the gold taken and the share per player", "and per party to party/raid chat.",
        "Never during combat." },
    PO_LINE_GOT = "Got %s",
    PO_LINE_SPEND = "leader spent %s",
    PO_LINE_SHARE = "Each %s (%d players)",
    PO_LINE_SHARE_PLUS = "Each %s (%d players, N+1)",
    PO_NOTHING = "No payout to announce in this record.",
    PO_MENU_EXCLUDE = "Leave out of the payout",
    PO_MENU_INCLUDE = "Put back into the payout",
    PO_TIP_EXCLUDED = "Left out of the payout",
    PO_HINT_EXCLUDE = "Right-click: leave out of the payout",
    PO_HINT_INCLUDE = "Right-click: put back into the payout",
    PO_TIP_SPEND = { "Leader spent", "Gold the leader paid in, such as items", "the leader bought. Added to the pot." },
    PO_TIP_PEOPLE = { "Headcount", "How many players share the gold.", "Left empty, the group size is used",
        "(for an earlier record, its player count)." },
    PO_TIP_PLUS_ONE = { "N+1", "Splits into one more share than the headcount.", "That share stays in the left over." },
    PO_CLOSE = "Close",
    PO_MENU = "Payout",
    PO_POSITION_RESET = "Moved the payout window back to its first spot.",
    HELP_PAYOUT = "Open the payout window",
    SETTINGS_PO_NAME = "Payout",
    SETTINGS_PO_ABOUT = "Records trades with this record's players\nand splits the gold taken by headcount.",
    SETTINGS_PO_NOTIFY = "Show a chat line after each recorded trade",
    SETTINGS_PO_NOTES = "Only trades with players in a record, up to 4 hours\nafter its last activity, are kept. Late settlement of\nthe last run (late gold, payouts) goes to that record.",
    SETTINGS_PO_RESET = "Reset window position",
}
local KO = {
    PO_TITLE = "정산",
    PO_COL_TIME = "시간",
    PO_COL_WHO = "상대",
    PO_COL_GOT = "받은 것",
    PO_COL_GAVE = "준 것",
    PO_EMPTY = "아직 거래가 없습니다.\n이 판 사람과 거래하면 여기에 쌓입니다.",
    PO_TOTALS = "받음 %s · 지급 %s",
    PO_SPEND = "공대장 지출",
    PO_GOLD_UNIT = "골드",
    PO_PEOPLE = "인원",
    PO_PEOPLE_UNIT = "명",
    PO_PLUS_ONE = "N+1",
    PO_SHARE = "1인당 %s",
    PO_SHARE_HOW = "(%s ÷ %d)",
    PO_PARTY = "파티당 %s (%d파티)",
    PO_PARTY_REST = "%d명 파티 %s",
    PO_LEFT = "나머지 %s",
    PO_NEED_PEOPLE = "인원을 적어 주세요",
    PO_HINT = "거래 우클릭: 정산에서 빼기",
    PO_ANNOUNCE = "정산 공지",
    PO_ANNOUNCE_TIP = { "정산 공지", "받은 골드와 1인당·파티당 골드를", "파티·공격대 채팅에 올립니다.",
        "전투 중에는 올리지 않습니다." },
    PO_LINE_GOT = "받음 %s",
    PO_LINE_SPEND = "공대장 지출 %s",
    PO_LINE_SHARE = "1인당 %s (%d명)",
    PO_LINE_SHARE_PLUS = "1인당 %s (%d명, N+1)",
    PO_NOTHING = "공지할 정산이 없습니다.",
    PO_MENU_EXCLUDE = "정산에서 빼기",
    PO_MENU_INCLUDE = "정산에 다시 넣기",
    PO_TIP_EXCLUDED = "정산에서 뺀 거래",
    PO_HINT_EXCLUDE = "우클릭: 정산에서 빼기",
    PO_HINT_INCLUDE = "우클릭: 정산에 다시 넣기",
    PO_TIP_SPEND = { "공대장 지출", "공대장이 산 템 값처럼 직접 낸 골드입니다.", "분배할 골드에 더합니다." },
    PO_TIP_PEOPLE = { "인원", "골드를 나눌 사람 수입니다.", "비워 두면 그룹 인원으로 셉니다",
        "(지난 기록은 기록에 있는 사람 수)." },
    PO_TIP_PLUS_ONE = { "N+1", "인원보다 한 몫 더 나눕니다.", "그 한 몫은 나머지에 남습니다." },
    PO_CLOSE = "닫기",
    PO_MENU = "정산",
    PO_POSITION_RESET = "정산 창을 처음 자리로 옮겼습니다.",
    HELP_PAYOUT = "정산 창 열기",
    SETTINGS_PO_NAME = "정산",
    SETTINGS_PO_ABOUT = "이 판 사람과 한 거래를 기록해,\n받은 골드를 인원으로 나눕니다.",
    SETTINGS_PO_NOTIFY = "거래가 기록되면 채팅창에 한 줄 보이기",
    SETTINGS_PO_NOTES = "기록에 있는 사람과, 기록의 마지막 활동 뒤\n4시간 안에 한 거래만 남깁니다.\n지난 판 정산(늦게 낸 골드, 분배금)은 지난 기록에 붙습니다.",
    SETTINGS_PO_RESET = "창 위치 처음으로",
}
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

local frame
local ui = {}
local rows = {}
local scroll = 0                      -- 거래 목록을 몇 줄 내려 보는지
local RefreshWindow = function() end

local function Money(copper)
    return ns.TradeMoney(copper)
end

local function Shown()
    return ns.ViewedSession and ns.ViewedSession() or nil
end

-------------------------------------------------------------------------------
-- 셈
-------------------------------------------------------------------------------
-- 인원을 비워 두면: 지금 기록이고 그룹에 있으면 그룹 인원, 아니면 기록에 있는 사람 수.
local function AutoHeadcount(session)
    local db = ns.GetDB()
    if db and session == db.session and IsInGroup() then
        return GetNumGroupMembers()
    end
    local count = 0
    for _ in pairs(session.members or {}) do
        count = count + 1
    end
    return count
end

local function Settlement(session)
    local payout = session.payout or {}
    local got, gave = 0, 0
    for _, trade in ipairs(session.trades or {}) do
        if not trade.excluded then
            got, gave = got + (trade.got or 0), gave + (trade.gave or 0)
        end
    end
    local spend = payout.spend or 0
    local people = payout.headcount or AutoHeadcount(session)
    local result = {
        got = got, gave = gave, spend = spend, pot = got + spend, people = people,
        plusOne = payout.plusOne and true or false,
    }
    result.divisor = people + (result.plusOne and 1 or 0)
    if people > 0 and result.pot > 0 then
        local share = math.floor(result.pot / (result.divisor * 10000)) * 10000
        if share == 0 then
            share = math.floor(result.pot / (result.divisor * 100)) * 100
        end
        result.share = share
        result.parties = math.floor(people / 5)
        result.restSeats = people % 5
        result.left = result.pot - share * people
    end
    return result
end

-- 파티당과 N명 파티(5로 나누고 남는 자리). 창과 공지가 같이 쓴다.
local function PartyParts(r)
    local parts = {}
    if r.parties > 0 then
        table.insert(parts, L.PO_PARTY:format(Money(r.share * 5), r.parties))
    end
    if r.restSeats > 0 then
        table.insert(parts, L.PO_PARTY_REST:format(r.restSeats, Money(r.share * r.restSeats)))
    end
    return parts
end

-------------------------------------------------------------------------------
-- 공지: 제목 줄 없이 세 줄(받음·공대장 지출, 1인당, 파티당·나머지). 나머지가 0이면 뺀다.
-------------------------------------------------------------------------------
local function AnnounceLines(r)
    local first = L.PO_LINE_GOT:format(Money(r.got))
    if r.spend > 0 then
        first = first .. " · " .. L.PO_LINE_SPEND:format(Money(r.spend))
    end
    local lines = { first, (r.plusOne and L.PO_LINE_SHARE_PLUS or L.PO_LINE_SHARE):format(Money(r.share), r.people) }
    local parts = PartyParts(r)
    if r.left > 0 then
        table.insert(parts, L.PO_LEFT:format(Money(r.left)))
    end
    if #parts > 0 then
        table.insert(lines, table.concat(parts, " · "))
    end
    return lines
end

local function Announce()
    if InCombatLockdown() then
        ns.Say(L.shareInCombat)
        return
    end
    local session = Shown()
    local r = session and Settlement(session)
    if not r or r.pot <= 0 then
        ns.Say(L.PO_NOTHING)
        return
    end
    if not r.share then
        ns.Say(L.PO_NEED_PEOPLE)
        return
    end
    ns.SendLines(AnnounceLines(r), session.test)
end

-------------------------------------------------------------------------------
-- 창
-------------------------------------------------------------------------------
local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    ns.GetDB().payoutPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    frame:SetUserPlaced(false)
end

local function PlaceFrame()
    local position = ns.GetDB().payoutPosition or DEFAULT_POSITION
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

local function ShowTip(owner, lines)
    GameTooltip:SetOwner(owner, "ANCHOR_TOP")
    GameTooltip:SetText(lines[1], 1, 1, 1)
    for index = 2, #lines do
        GameTooltip:AddLine(lines[index], 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end

local function AddSide(title, copper, items)
    if (copper or 0) <= 0 and not (items and #items > 0) then
        return
    end
    GameTooltip:AddLine(title, 1, 0.82, 0)
    if copper and copper > 0 then
        GameTooltip:AddLine("  " .. Money(copper), 1, 1, 1)
    end
    for _, item in ipairs(items or {}) do
        GameTooltip:AddLine("  " .. (item.count > 1 and L.TR_ITEM_COUNT:format(item.link, item.count) or item.link))
    end
end

-- 거래 줄 툴팁: 언제·누구, 받은 것·준 것을 다(템 링크까지), 그리고 우클릭 안내.
local function TradeTooltip(owner, session, entry)
    if not entry then
        return
    end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local member = session and session.members and session.members[entry.who]
    GameTooltip:SetText(date("%H:%M:%S", entry.at or 0) .. "  "
        .. ns.ColoredName(member or { name = entry.name }, entry.who), 1, 1, 1)
    if entry.excluded then
        GameTooltip:AddLine(L.PO_TIP_EXCLUDED, 1, 0.5, 0.25)
    end
    AddSide(L.PO_COL_GOT, entry.got, entry.gotItems)
    AddSide(L.PO_COL_GAVE, entry.gave, entry.gaveItems)
    GameTooltip:AddLine(entry.excluded and L.PO_HINT_INCLUDE or L.PO_HINT_EXCLUDE, 0.6, 0.6, 0.6)
    GameTooltip:Show()
end

local function ToggleExcluded(entry)
    entry.excluded = (not entry.excluded) or nil
    RefreshWindow()
end

local function OpenRowMenu(owner, entry)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ToggleExcluded(entry)
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(date("%H:%M", entry.at or 0) .. "  " .. (entry.name or entry.who or "?"))
        root:CreateButton(entry.excluded and L.PO_MENU_INCLUDE or L.PO_MENU_EXCLUDE, function()
            ToggleExcluded(entry)
        end)
    end)
end

-- 받은 것·준 것 칸: 템 아이콘(많아야 3개) 뒤에 금액. 템이 더 있으면 금액 앞에 +N.
local function NewCell(row, key)
    local cell = { icons = {} }
    for index = 1, MAX_ICONS do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ICON, ICON)
        icon:SetPoint("LEFT", row, "LEFT", COLUMN_X[key] + (index - 1) * (ICON + 2), 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        cell.icons[index] = icon
    end
    cell.text = ns.NewText(row, 11)
    return cell
end

local function FillCell(row, cell, key, copper, items)
    local count = items and #items or 0
    local shown = math.min(count, MAX_ICONS)
    for index, icon in ipairs(cell.icons) do
        if index <= shown then
            local _, _, _, _, texture = GetItemInfoInstant(items[index].link)
            icon:SetTexture(texture or 134400)
            icon:Show()
        else
            icon:Hide()
        end
    end
    local parts = {}
    if count > MAX_ICONS then
        table.insert(parts, "+" .. (count - MAX_ICONS))
    end
    if copper and copper > 0 then
        table.insert(parts, Money(copper))
    end
    local offset = shown > 0 and shown * (ICON + 2) + 2 or 0
    cell.text:ClearAllPoints()
    cell.text:SetPoint("LEFT", row, "LEFT", COLUMN_X[key] + offset, 0)
    cell.text:SetWidth(COLUMN_WIDTH[key] - offset)
    cell.text:SetText(table.concat(parts, " "))
end

local function NewRow(index, wheel)
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(WIDTH - 12, ROW)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 0, -LIST_TOP - (index - 1) * ROW)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetPoint("TOPLEFT", row, "TOPLEFT", 6, 0)
    row.back:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 0)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(row.back)
    highlight:SetColorTexture(1, 1, 1, 0.08)
    row.time = ns.NewText(row, 11, 0.6, 0.6, 0.6)
    row.time:SetPoint("LEFT", row, "LEFT", COLUMN_X.time, 0)
    row.time:SetWidth(COLUMN_WIDTH.time)
    row.who = ns.NewText(row, 11)
    row.who:SetPoint("LEFT", row, "LEFT", COLUMN_X.who, 0)
    row.who:SetWidth(COLUMN_WIDTH.who)
    row.got = NewCell(row, "got")
    row.gave = NewCell(row, "gave")
    row:SetScript("OnEnter", function(self)
        TradeTooltip(self, self.session, self.entry)
    end)
    row:SetScript("OnLeave", ns.HideTooltip)
    row:SetScript("OnClick", function(self, button)
        if button == "RightButton" and self.entry then
            OpenRowMenu(self, self.entry)
        end
    end)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", wheel)
    return row
end

-- 숫자 입력칸: 비어 있으면 회색 안내 숫자(placeholder)를 보인다. 입력은 바로 저장하고 셈을 다시 한다.
local function NewBox(width, letters, onChange, tooltip)
    local box = CreateFrame("EditBox", nil, frame)
    box:SetSize(width, 18)
    box:SetFont(ns.FONT, 12, "")
    box:SetTextInsets(4, 4, 0, 0)
    box:SetJustifyH("RIGHT")
    box:SetAutoFocus(false)
    box:SetNumeric(true)
    box:SetMaxLetters(letters)
    local back = box:CreateTexture(nil, "BACKGROUND")
    back:SetAllPoints()
    back:SetColorTexture(1, 1, 1, 0.08)
    box.placeholder = ns.NewText(box, 11, 0.5, 0.5, 0.5)
    box.placeholder:SetPoint("RIGHT", box, "RIGHT", -4, 0)
    box.Update = function()
        box.placeholder:SetShown(box:GetText() == "" and not box:HasFocus())
    end
    box:SetScript("OnEditFocusGained", box.Update)
    box:SetScript("OnEditFocusLost", box.Update)
    box:SetScript("OnTextChanged", function(self, userInput)
        self.Update()
        if userInput then
            onChange(tonumber(self:GetText()))
        end
    end)
    box:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    box:SetScript("OnEnter", function(self)
        ShowTip(self, tooltip)
    end)
    box:SetScript("OnLeave", ns.HideTooltip)
    return box
end

-- 지금 보는 기록의 정산 입력(없으면 만든다). 입력을 바꿀 때만 부른다.
local function PayoutOf(session)
    session.payout = session.payout or {}
    return session.payout
end

local function CreateWindow()
    frame = CreateFrame("Frame", "LootCountPayoutFrame", UIParent)
    frame:SetSize(WIDTH, HEIGHT)
    PlaceFrame()
    frame:SetFrameStrata("MEDIUM")
    frame:SetToplevel(true)
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", function(self)
        self:StartMoving()
    end)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    frame:Hide()
    table.insert(UISpecialFrames, "LootCountPayoutFrame")   -- ESC로 닫기
    ns.Decorate(frame)
    ns.Divider(frame, -HEADER + 3)

    ui.title = ns.NewText(frame, 14, 1, 0.82, 0)
    ui.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    ui.title:SetWidth(WIDTH - 50)
    ui.close = ns.NewButton(frame, "X", 20, function()
        frame:Hide()
    end, { L.PO_CLOSE })
    ui.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)

    -- 거래 목록: 열 이름, 줄, 스크롤(Rolls.lua와 같은 모양: 휠, 또는 오른쪽 금색 손잡이 끌기)
    local columns = { time = L.PO_COL_TIME, who = L.PO_COL_WHO, got = L.PO_COL_GOT, gave = L.PO_COL_GAVE }
    for key, label in pairs(columns) do
        local text = ns.NewText(frame, 10, 0.6, 0.6, 0.6)
        text:SetPoint("TOPLEFT", frame, "TOPLEFT", COLUMN_X[key], -HEADER - 2)
        text:SetWidth(COLUMN_WIDTH[key])
        text:SetText(label)
    end
    local function Wheel(_, delta)
        scroll = scroll - delta
        RefreshWindow()
    end
    for index = 1, MAX_ROWS do
        rows[index] = NewRow(index, Wheel)
    end
    ui.empty = ns.NewText(frame, 12, 0.7, 0.7, 0.7)
    ui.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -LIST_TOP - 6)
    ui.empty:SetWidth(WIDTH - 24)
    ui.empty:SetWordWrap(true)
    ui.empty:SetSpacing(3)
    ui.empty:SetText(L.PO_EMPTY)
    ui.track = frame:CreateTexture(nil, "ARTWORK")
    ui.track:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -LIST_TOP)
    ui.track:SetSize(4, MAX_ROWS * ROW)
    ui.track:SetColorTexture(1, 1, 1, 0.08)
    ui.thumb = CreateFrame("Frame", nil, frame)
    ui.thumb:SetWidth(10)                     -- 잡기 쉽게 그림(4픽셀)보다 넓게 받는다
    ui.thumb.bar = ui.thumb:CreateTexture(nil, "OVERLAY")
    ui.thumb.bar:SetPoint("TOP", ui.thumb, "TOP", 0, 0)
    ui.thumb.bar:SetPoint("BOTTOM", ui.thumb, "BOTTOM", 0, 0)
    ui.thumb.bar:SetWidth(4)
    ui.thumb.bar:SetColorTexture(1, 0.82, 0, 0.6)
    ui.thumb:EnableMouse(true)
    ui.thumb:SetScript("OnMouseDown", function(self)
        local _, y = GetCursorPosition()
        self.dragFrom, self.dragScroll = y / self:GetEffectiveScale(), scroll
    end)
    ui.thumb:SetScript("OnMouseUp", function(self)
        self.dragFrom = nil
    end)
    ui.thumb:SetScript("OnUpdate", function(self)
        if not self.dragFrom then
            return
        end
        if not IsMouseButtonDown("LeftButton") then
            self.dragFrom = nil
            return
        end
        local _, y = GetCursorPosition()
        local moved = (self.dragFrom - y / self:GetEffectiveScale()) * self.range / math.max(self.free, 1)
        local wanted = self.dragScroll + math.floor(moved + 0.5)
        if wanted ~= scroll then
            scroll = wanted
            RefreshWindow()
        end
    end)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", Wheel)

    -- 합계, 입력(공대장 지출, 인원, N+1), 셈
    ns.Divider(frame, -SUMMARY_TOP + 4)
    ui.totals = ns.NewText(frame, 12)
    ui.totals:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -SUMMARY_TOP - 2)
    ui.totals:SetWidth(WIDTH - 20)

    local spendLabel = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    spendLabel:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -SUMMARY_TOP - 26)
    spendLabel:SetText(L.PO_SPEND)
    ui.spend = NewBox(64, 7, function(value)
        if ui.session then
            PayoutOf(ui.session).spend = value and value > 0 and value * 10000 or nil
            RefreshWindow()
        end
    end, L.PO_TIP_SPEND)
    ui.spend:SetPoint("LEFT", spendLabel, "RIGHT", 6, 0)
    ui.spend.placeholder:SetText("0")
    local goldUnit = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    goldUnit:SetPoint("LEFT", ui.spend, "RIGHT", 4, 0)
    goldUnit:SetText(L.PO_GOLD_UNIT)

    local peopleLabel = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    peopleLabel:SetPoint("LEFT", goldUnit, "RIGHT", 16, 0)
    peopleLabel:SetText(L.PO_PEOPLE)
    ui.people = NewBox(34, 3, function(value)
        if ui.session then
            PayoutOf(ui.session).headcount = value and value > 0 and value or nil
            RefreshWindow()
        end
    end, L.PO_TIP_PEOPLE)
    ui.people:SetPoint("LEFT", peopleLabel, "RIGHT", 6, 0)
    local peopleUnit = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    peopleUnit:SetPoint("LEFT", ui.people, "RIGHT", 4, 0)
    peopleUnit:SetText(L.PO_PEOPLE_UNIT)

    ui.plus = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    ui.plus:SetSize(22, 22)
    ui.plus:SetPoint("LEFT", peopleUnit, "RIGHT", 12, 0)
    ui.plus:SetScript("OnClick", function(self)
        if ui.session then
            PayoutOf(ui.session).plusOne = self:GetChecked() and true or nil
        end
        RefreshWindow()
    end)
    ui.plus:SetScript("OnEnter", function(self)
        ShowTip(self, L.PO_TIP_PLUS_ONE)
    end)
    ui.plus:SetScript("OnLeave", ns.HideTooltip)
    local plusLabel = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    plusLabel:SetPoint("LEFT", ui.plus, "RIGHT", 2, 0)
    plusLabel:SetText(L.PO_PLUS_ONE)

    ui.share = ns.NewText(frame, 14, 1, 0.82, 0)
    ui.share:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -SUMMARY_TOP - 52)
    ui.how = ns.NewText(frame, 11, 0.6, 0.6, 0.6)
    ui.how:SetPoint("LEFT", ui.share, "RIGHT", 8, 0)
    -- 파티당 줄과 나머지 줄: 한 줄에 붙이면 380px을 넘을 수 있어(약 450px) 나눈다.
    ui.party = ns.NewText(frame, 12)
    ui.party:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -SUMMARY_TOP - 74)
    ui.party:SetWidth(WIDTH - 20)
    ui.left = ns.NewText(frame, 12, 0.8, 0.8, 0.8)
    ui.left:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -SUMMARY_TOP - 92)
    ui.left:SetWidth(WIDTH - 20)

    ui.hint = ns.NewText(frame, 10, 0.55, 0.55, 0.55)
    ui.hint:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 9)
    ui.hint:SetWidth(WIDTH - 100)
    ui.hint:SetText(L.PO_HINT)
    ui.announce = ns.NewButton(frame, L.PO_ANNOUNCE, 64, Announce, L.PO_ANNOUNCE_TIP)
    ui.announce:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 6)

    -- 보는 기록이 바뀌거나 거래·그룹 인원이 바뀌면 보이도록, 보이는 동안 1초마다 다시 그린다.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed >= 1 then
            elapsed = 0
            RefreshWindow()
        end
    end)
    if ns.DockRegister then
        ns.DockRegister("payout", frame, 5, PlaceFrame, false, L.PO_TITLE)   -- 본 창 오른쪽에 붙는다(Dock.lua)
    end
end

local function FillSummary(session)
    if not session then
        ui.totals:SetText("")
        ui.share:SetText("")
        ui.how:SetText("")
        ui.party:SetText("")
        ui.left:SetText("")
        return
    end
    local r = Settlement(session)
    local payout = session.payout or {}
    ui.totals:SetText(L.PO_TOTALS:format(Money(r.got), Money(r.gave)))
    if not ui.spend:HasFocus() then
        ui.spend:SetText(payout.spend and tostring(math.floor(payout.spend / 10000)) or "")
    end
    ui.spend.Update()
    if not ui.people:HasFocus() then
        ui.people:SetText(payout.headcount and tostring(payout.headcount) or "")
    end
    ui.people.placeholder:SetText(tostring(AutoHeadcount(session)))
    ui.people.Update()
    ui.plus:SetChecked(r.plusOne)
    if r.share then
        ui.share:SetText(L.PO_SHARE:format(Money(r.share)))
        ui.how:SetText(L.PO_SHARE_HOW:format(Money(r.pot), r.divisor))
        ui.party:SetText(table.concat(PartyParts(r), " · "))
        ui.left:SetText(L.PO_LEFT:format(Money(r.left)))
    else
        ui.share:SetText(r.pot > 0 and L.PO_NEED_PEOPLE or L.PO_SHARE:format(Money(0)))
        ui.how:SetText("")
        ui.party:SetText("")
        ui.left:SetText("")
    end
end

RefreshWindow = function()
    if not (frame and frame:IsShown()) then
        return
    end
    local session = Shown()
    ui.session = session
    local trades = session and session.trades or {}
    local name = session and not session.upcoming and (session.mapName or L.beforeDungeon)
    ui.title:SetText(name and (L.PO_TITLE .. " · " .. name) or L.PO_TITLE)

    -- 최신 거래가 맨 위
    local visible = math.min(#trades, MAX_ROWS)
    scroll = math.max(0, math.min(scroll, #trades - visible))
    for index, row in ipairs(rows) do
        local entry = index <= visible and trades[#trades - scroll - index + 1] or nil
        row.entry, row.session = entry, session
        if entry then
            local member = session.members and session.members[entry.who]
            row.time:SetText(date("%H:%M", entry.at or 0))
            row.who:SetText(ns.ColoredName(member or { name = entry.name }, entry.who))
            FillCell(row, row.got, "got", entry.got, entry.gotItems)
            FillCell(row, row.gave, "gave", entry.gave, entry.gaveItems)
            row:SetAlpha(entry.excluded and 0.4 or 1)
            row.back:SetColorTexture(1, 1, 1, (index + scroll) % 2 == 0 and 0.04 or 0)
            row:Show()
        else
            row:Hide()
        end
    end
    ui.empty:SetShown(#trades == 0)
    if #trades > MAX_ROWS then
        local height = MAX_ROWS * ROW
        local thumbHeight = math.max(12, math.floor(height * MAX_ROWS / #trades))
        ui.thumb.range, ui.thumb.free = #trades - MAX_ROWS, height - thumbHeight
        ui.thumb:SetHeight(thumbHeight)
        ui.thumb:ClearAllPoints()
        ui.thumb:SetPoint("TOP", ui.track, "TOP", 0, -ui.thumb.free * scroll / ui.thumb.range)
        ui.track:Show()
        ui.thumb:Show()
    else
        ui.track:Hide()
        ui.thumb:Hide()
    end
    FillSummary(session)
end

local function ShowWindow()
    if not frame then
        CreateWindow()
    end
    frame:Show()
    RefreshWindow()
end

-------------------------------------------------------------------------------
-- LootCount.lua·Trades.lua와 잇는 곳
-------------------------------------------------------------------------------
ns.TogglePayout = function()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ShowWindow()
    end
end
ns.RefreshPayout = function()
    RefreshWindow()
end
ns.PayoutSettlement = Settlement      -- 본 창 골팟 화면의 아래 줄(받음 · 1인당)
ns.AnnouncePayout = Announce          -- 본 창 골팟 화면의 [정산 공지]
ns.ShowPayout = ShowWindow            -- 본 창을 골팟 화면으로 바꾸면 정산 창을 연다(붙는 창)

ns.shareMenu = ns.shareMenu or {}
table.insert(ns.shareMenu, { key = "PO_MENU", func = Announce })
ns.slash = ns.slash or {}
ns.slash["정산"] = ns.TogglePayout
ns.slash.payout = ns.TogglePayout
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 정산", en = "/lootledger payout", key = "HELP_PAYOUT" })

-- 설정 > 애드온 > Loot Ledger > 정산
ns.onSettings = ns.onSettings or {}
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_PO_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_PO_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_PO_ABOUT)

    local notify = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    notify:SetSize(26, 26)
    notify:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -14)
    notify:SetScript("OnClick", function(self)
        db.tradeNotify = self:GetChecked() and true or false
    end)
    local notifyLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    notifyLabel:SetPoint("LEFT", notify, "RIGHT", 4, 0)
    notifyLabel:SetText(L.SETTINGS_PO_NOTIFY)

    local notes = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    notes:SetPoint("TOPLEFT", notify, "BOTTOMLEFT", 4, -12)
    notes:SetJustifyH("LEFT")
    notes:SetSpacing(3)
    notes:SetTextColor(0.7, 0.7, 0.7)
    notes:SetText(L.SETTINGS_PO_NOTES)

    local reset = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("TOPLEFT", notes, "BOTTOMLEFT", 0, -16)
    reset:SetText(L.SETTINGS_PO_RESET)
    reset:SetScript("OnClick", function()
        db.payoutPosition = nil
        if frame then
            PlaceFrame()
        end
        if ns.DockReset then
            ns.DockReset("payout")        -- 처음 자리 = 본 창 오른쪽에 다시 붙이기
        end
        ns.Say(L.PO_POSITION_RESET)
    end)

    notify:SetChecked(db.tradeNotify ~= false)
    page:SetScript("OnShow", function()
        notify:SetChecked(db.tradeNotify ~= false)
    end)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_PO_NAME)
end)
