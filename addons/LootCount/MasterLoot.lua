-- Loot Ledger · 전리품 나누기: 전리품 담당자일 때 전리품 창의 템을 주사위로 부르고(파티 채팅과 주사위 창),
-- 주사위 승자나 선입자, 또는 고른 사람에게 바로 준다.
-- 포에버에 GiveMasterLoot, GetMasterLootCandidate, C_PartyInfo.GetLootMethod가 있는 것을 확인했다
-- (2026-11-18, 게임에서 /run print). 받을 사람이 있는 칸만 나눌 템으로 본다(전리품 담당자일 때만 있다).
-- 줄 때는 한 번 더 묻고, 그 사이 전리품 창이 바뀌었으면 주지 않는다. 받은 사람의 획득 줄이 오면
-- LootCount.lua가 기록한다. LootCount.lua와 Rolls.lua가 ns로 내보낸 함수를 쓴다.
local _, ns = ...
local L = ns.L

local WIDTH = 360
local HEADER = 30
local ROW = 38
local FOOTER = 8
local MAX_ROWS = 8
local MAX_CANDIDATES = 40             -- GetMasterLootCandidate 번호는 공격대 자리(1-40)라 사이가 빌 수 있다
local DEFAULT_POSITION = { point = "TOP", relPoint = "TOP", x = -340, y = -160 }

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    ML_TITLE = "Master loot",
    ML_CALL = "Roll",
    ML_CALL_TIP = { "Call a roll", "Posts the item to party or raid chat to ask for /roll", "and starts a round for it in the roll window.",
        "Right-click: call for off spec or everyone." },
    ML_CALL_MAIN = "[Roll] %s: main spec only (%s)",
    ML_CALL_MAIN_BOE = "[Roll] %s: main spec, equip now only (%s)",
    ML_CALL_OFF = "[Roll] %s: off spec (%s)",
    ML_CALL_ALL = "[Roll] %s: everyone (%s)",
    ML_CALL_NOCOUNT = "not counted",
    ML_GIVE = "Give",
    ML_GIVE_TIP = { "Give", "Gives this item to the player you pick.", "The roll winner and the reserver come first." },
    ML_GIVE_TITLE = "Give to",
    ML_CALL_LINE = "[Roll] Please /roll for %s",
    ML_CALL_NEED = "[Roll] %s: /roll only if you need it",
    ML_CALL_ANY = "[Roll] %s: anyone may /roll",   -- "everyone"은 전원 판 말이라 쓰지 않는다(Rolls.lua ALL_WORDS)
    ML_CALL_RECIPE = "[Roll] %s: /roll only if you can learn it now",
    ML_INFO_RESERVED = "Reserved: %s",
    ML_INFO_WINNER = "Roll winner: %s (%d)",
    ML_INFO_ROLLING = "Rolling",
    ML_MENU_WINNER = "Winner %s (%d)",
    ML_MENU_RESERVED = "Reserved by %s",
    ML_GIVE_CONFIRM = "Give this to %s?\n%s",
    ML_GONE = "That item is no longer in the loot window.",
    ML_NOT_CANDIDATE = "%s can't receive this item.",
    ML_IN_COMBAT = "Call the roll after combat.",
    ML_NO_LOOT = "No loot window to hand out as master looter.",
    ML_CLOSE = "Close",
    ML_TEST_API_YES = "Master loot: available (give items from Loot Ledger)",
    ML_TEST_API_NO = "Master loot: not on this client",
    ML_POSITION_RESET = "Moved the master loot window back to its first spot.",
    HELP_MASTER_LOOT = "Open the master loot window",
    SETTINGS_ML_NAME = "Master loot",
    SETTINGS_ML_ABOUT = "When you are master looter, call rolls for the items\nin the loot window and give them straight to the winner.",
    SETTINGS_ML_POPUP = "Show this window when you open loot as master looter",
    SETTINGS_ML_NOTES = "Giving an item asks once more first.\nThe item is recorded when the receiver's loot line comes in.",
    SETTINGS_ML_RESET = "Reset window position",
}
local KO = {
    ML_TITLE = "전리품 나누기",
    ML_CALL = "주사위",
    ML_CALL_TIP = { "주사위 요청", "파티·공격대 채팅에 템을 올려 주사위를 부르고,", "주사위 창에서 이 템으로 판을 시작합니다.",
        "오른쪽 클릭: 부특·전원으로 부르기" },
    ML_CALL_MAIN = "[주사위] %s 주특만 굴려 주세요 (%s)",
    ML_CALL_MAIN_BOE = "[주사위] %s 주특 즉시 착용자만 굴려 주세요 (%s)",
    ML_CALL_OFF = "[주사위] %s 부특 굴려 주세요 (%s)",
    ML_CALL_ALL = "[주사위] %s 전원 굴려 주세요 (%s)",
    ML_CALL_NOCOUNT = "득 안 셈",
    ML_GIVE = "주기",
    ML_GIVE_TIP = { "주기", "고른 사람에게 이 템을 줍니다.", "주사위 승자와 선입자가 맨 위에 나옵니다." },
    ML_GIVE_TITLE = "누구에게 줄까요",
    ML_CALL_LINE = "[주사위] %s 굴려 주세요",
    ML_CALL_NEED = "[주사위] %s 필요한 분만 굴려 주세요",
    ML_CALL_ANY = "[주사위] %s 모두 굴려 주세요",
    ML_CALL_RECIPE = "[주사위] %s 바로 배울 수 있는 분만 굴려 주세요",
    ML_INFO_RESERVED = "선입: %s",
    ML_INFO_WINNER = "주사위 승자: %s (%d)",
    ML_INFO_ROLLING = "주사위 굴리는 중",
    ML_MENU_WINNER = "승자 %s (%d)",
    ML_MENU_RESERVED = "선입자 %s",
    ML_GIVE_CONFIRM = "%s님에게 줄까요?\n%s",
    ML_GONE = "그 템이 전리품 창에 없습니다.",
    ML_NOT_CANDIDATE = "%s님은 이 템을 받을 수 없습니다.",
    ML_IN_COMBAT = "전투가 끝난 뒤에 주사위를 불러 주세요.",
    ML_NO_LOOT = "전리품 담당자로 연 전리품 창이 없습니다.",
    ML_CLOSE = "닫기",
    ML_TEST_API_YES = "전리품 담당자 기능: 있음 (Loot Ledger에서 바로 줄 수 있음)",
    ML_TEST_API_NO = "전리품 담당자 기능: 없음",
    ML_POSITION_RESET = "전리품 나누기 창을 처음 자리로 옮겼습니다.",
    HELP_MASTER_LOOT = "전리품 나누기 창 열기",
    SETTINGS_ML_NAME = "전리품 나누기",
    SETTINGS_ML_ABOUT = "전리품 담당자일 때 전리품 창의 템을 주사위로 부르고,\n승자나 선입자에게 바로 줍니다.",
    SETTINGS_ML_POPUP = "전리품 담당자로 전리품 창을 열면 이 창 보이기",
    SETTINGS_ML_NOTES = "주기 전에 한 번 더 묻습니다.\n받은 사람의 획득 줄이 오면 기록에 들어갑니다.",
    SETTINGS_ML_RESET = "창 위치 처음으로",
}
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

local frame
local rows = {}
local ui = {}
local RefreshWindow = function() end

local function ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- 이 칸의 템을 받을 수 있는 사람. 전리품 담당자일 때만 있다. index는 GiveMasterLoot에 넘기는 번호다.
local function Candidates(slot)
    local list = {}
    if not GetMasterLootCandidate then
        return list
    end
    for index = 1, MAX_CANDIDATES do
        local ok, name = pcall(GetMasterLootCandidate, slot, index)
        name = ok and ns.Plain(name) or nil
        if type(name) == "string" and name ~= "" then
            table.insert(list, { index = index, name = name, key = ns.KeyOf(name) })
        end
    end
    return list
end

-- 전리품 창에서 나눌 템: 받을 사람이 있는 칸(전리품 담당자가 나눠야 하는 템)만.
local function LootItems()
    local items = {}
    if not (GetNumLootItems and GetLootSlotLink) then
        return items
    end
    for slot = 1, GetNumLootItems() do
        local link = ns.Plain(GetLootSlotLink(slot))
        if type(link) == "string" and link:find("|Hitem:", 1, true) then
            local candidates = Candidates(slot)
            if #candidates > 0 then
                table.insert(items, { slot = slot, link = link, id = ItemID(link), candidates = candidates })
            end
        end
    end
    return items
end

-- 이 템을 선입한 사람(아직 받지 않은 선입). 지금 기록에서 먼저, 아직 붙지 않은 다음 판 선입에서도 찾는다.
local function Reserver(id)
    local db = ns.GetDB()
    local lists = { db.session and db.session.claims or {}, db.nextClaims or {} }
    for _, claims in ipairs(lists) do
        for _, claim in ipairs(claims) do
            if id and claim.id == id and not claim.done then
                return claim
            end
        end
    end
    return nil
end

-- 받을 사람 이름에 직업색을 입힌다(지금 기록에 있는 사람이면).
local function CandidateName(candidate)
    local session = ns.GetDB().session
    local member = session and session.members[candidate.key]
    return ns.ColoredName({ name = candidate.name, class = member and member.class }, candidate.key)
end

-- 줄 둘째 칸: 선입자와 주사위 판 상태.
local function InfoText(item)
    local parts = {}
    local claim = Reserver(item.id)
    if claim then
        table.insert(parts, "|cffffd100" .. L.ML_INFO_RESERVED:format(claim.name or claim.owner) .. "|r")
    end
    if ns.RollWinner then
        local winner, rolling = ns.RollWinner(item.link)
        if winner then
            table.insert(parts, "|cff4dff4d" .. L.ML_INFO_WINNER:format(winner.name, winner.roll) .. "|r")
        elseif rolling then
            table.insert(parts, L.ML_INFO_ROLLING)
        end
    end
    return table.concat(parts, "  ·  ")
end

-------------------------------------------------------------------------------
-- 주사위 요청과 주기
-------------------------------------------------------------------------------
-- 주사위 요청 글: 룰대로 누가 굴릴지 붙인다. 도안은 판 종류와 상관없이 바로 배울 수 있는 사람이다.
-- 2026-12-03 공격대 지원: kind "off"(부특)면 "부특 굴려 주세요 (규칙[, 득 안 셈])". 공격대 기록의 주특은
-- "주특만 굴려 주세요 (규칙)". 5인 기록의 주특은 예전처럼 획귀면 필요한 사람, 템 정보를 아직 못 불러왔으면
-- 그냥 "굴려 주세요". 5인 기록의 착귀는 판 종류와 상관없이 누구나다.
-- 2026-12-06 부른 대로 셈: kind "all"(전원)이면 "전원 굴려 주세요 (높은 수, 득 안 셈)". 공격대 기록은 착귀도
-- 기록하고 종류대로 부른다(주특은 "주특 즉시 착용자만"). 글의 종류 말(주특·부특·전원)이 내 채팅 줄로 돌아오면
-- Rolls.lua가 같은 판으로 알아본다. test면 테스트 기록을 본다(주사위 창 [부르기]).
-- 모의: tests/LootCount/test_raid_rolls.py (call_line)
local function CallLine(link, kind, test)
    local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
    local _, _, _, _, _, _, _, _, _, _, _, classID, _, bindType = GetItemInfo(link)
    local raid = ns.IsRaidRecord(test)
    if classID == 9 then              -- 도안(Enum.ItemClass.Recipe)
        return L.ML_CALL_RECIPE:format(link)
    elseif bindType == 2 and not raid then   -- 5인 기록의 착용 시 귀속
        return L.ML_CALL_ANY:format(link)
    end
    local db = ns.GetDB()
    if kind == "all" then
        return L.ML_CALL_ALL:format(link, L["ROLL_MODE_" .. ns.RollModeFor("all")] .. ", " .. L.ML_CALL_NOCOUNT)
    end
    if kind == "off" then
        local note = L["ROLL_MODE_" .. ns.RollModeFor("off")]
        if db.offspecCounts ~= true then
            note = note .. ", " .. L.ML_CALL_NOCOUNT
        end
        return L.ML_CALL_OFF:format(link, note)
    end
    if raid then
        local line = bindType == 2 and L.ML_CALL_MAIN_BOE or L.ML_CALL_MAIN
        return line:format(link, L["ROLL_MODE_" .. ns.RollModeFor("main")])
    end
    if bindType == 1 then             -- 획득 시 귀속
        return L.ML_CALL_NEED:format(link)
    end
    return L.ML_CALL_LINE:format(link)
end

-- kind: "main"(주특, 왼쪽 클릭), "off"(부특), "all"(전원). 부특과 전원은 오른쪽 클릭 메뉴에서 고른다.
-- 시체에서 바로 준 템의 부른 판은 그 사람이 받은 줄이 기록될 때 LootCount.lua AddLoot가 지금 판을 보고 붙인다.
local function CallRoll(item, kind)
    if InCombatLockdown() then
        ns.Say(L.ML_IN_COMBAT)
        return
    end
    ns.SendLines({ CallLine(item.link, kind, false) }, false)
    if ns.StartRollRound then
        ns.StartRollRound(item.link, kind)
    end
    RefreshWindow()
end

-- [주사위] 오른쪽 클릭(2026-12-06): 부특이나 전원으로 부르기. 글은 주사위 창 [부르기]의 것을 쓴다(Rolls.lua).
local function OpenCallKindMenu(owner, item)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        CallRoll(item, "off")
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(item.link)
        root:CreateButton(L.ROLL_CALL_OFF, function()
            CallRoll(item, "off")
        end)
        root:CreateButton(L.ROLL_CALL_ALL, function()
            CallRoll(item, "all")
        end)
    end)
end

ns.CallLine = CallLine                -- Rolls.lua [부르기]도 같은 글을 쓴다

-- 묻는 사이 전리품 창이 바뀌었을 수 있다: 같은 칸에 같은 템이 있고 그 사람이 받을 수 있을 때만 준다.
StaticPopupDialogs.LOOTCOUNT_GIVE = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, data)
        if type(data) ~= "table" then
            return
        end
        if ns.Plain(GetLootSlotLink(data.slot)) ~= data.link then
            ns.Say(L.ML_GONE)
            return
        end
        for _, candidate in ipairs(Candidates(data.slot)) do
            if candidate.name == data.name then
                GiveMasterLoot(data.slot, candidate.index)
                return
            end
        end
        ns.Say(L.ML_NOT_CANDIDATE:format(data.name))
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function AskGive(item, candidate)
    StaticPopup_Show("LOOTCOUNT_GIVE", L.ML_GIVE_CONFIRM:format(candidate.name, item.link), nil,
        { slot = item.slot, link = item.link, name = candidate.name })
end

-- 주기 메뉴: 주사위 승자와 선입자를 맨 위에, 그다음 받을 수 있는 모든 사람.
local function OpenGiveMenu(owner, item)
    if not (item and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local function Find(key)
        for _, candidate in ipairs(item.candidates) do
            if candidate.key == key then
                return candidate
            end
        end
        return nil
    end
    local winner = ns.RollWinner and ns.RollWinner(item.link)
    local claim = Reserver(item.id)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.ML_GIVE_TITLE)
        local winnerCandidate = winner and Find(winner.key)
        local claimCandidate = claim and Find(claim.owner)
        if winnerCandidate then
            root:CreateButton(L.ML_MENU_WINNER:format(winner.name, winner.roll), function()
                AskGive(item, winnerCandidate)
            end)
        end
        if claimCandidate and claimCandidate ~= winnerCandidate then
            root:CreateButton(L.ML_MENU_RESERVED:format(claim.name or claim.owner), function()
                AskGive(item, claimCandidate)
            end)
        end
        if winnerCandidate or claimCandidate then
            root:CreateDivider()
        end
        for _, candidate in ipairs(item.candidates) do
            root:CreateButton(CandidateName(candidate), function()
                AskGive(item, candidate)
            end)
        end
    end)
end

-------------------------------------------------------------------------------
-- 창
-------------------------------------------------------------------------------
local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    ns.GetDB().masterLootPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    frame:SetUserPlaced(false)
end

local function PlaceFrame()
    local position = ns.GetDB().masterLootPosition or DEFAULT_POSITION
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

local function NewRow(index)
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDTH - 16, ROW)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -HEADER - (index - 1) * ROW)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.04)
    -- 템: 마우스를 올리면 템 툴팁, Shift+클릭하면 채팅에 링크
    row.item = CreateFrame("Button", nil, row)
    row.item:SetPoint("TOPLEFT", row, "TOPLEFT", 2, -2)
    row.item:SetSize(WIDTH - 16 - 124, ROW - 4)
    row.icon = row.item:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(22, 22)
    row.icon:SetPoint("LEFT", row.item, "LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.link = ns.NewText(row.item, 12)
    row.link:SetPoint("TOPLEFT", row.item, "TOPLEFT", 30, -3)
    row.link:SetWidth(WIDTH - 16 - 124 - 32)
    row.info = ns.NewText(row.item, 11, 0.75, 0.75, 0.75)
    row.info:SetPoint("TOPLEFT", row.link, "BOTTOMLEFT", 0, -3)
    row.info:SetWidth(WIDTH - 16 - 124 - 32)
    row.item:SetScript("OnEnter", function(self)
        local data = self:GetParent().data
        local hyperlink = data and data.link:match("|H(item:[^|]+)|h")
        if hyperlink then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink(hyperlink)
            GameTooltip:Show()
        end
    end)
    row.item:SetScript("OnLeave", ns.HideTooltip)
    row.item:SetScript("OnClick", function(self)
        local data = self:GetParent().data
        if data and IsModifiedClick("CHATLINK") then
            ns.InsertLink(data.link)
        end
    end)
    row.give = ns.NewButton(row, L.ML_GIVE, 52, function(self)
        OpenGiveMenu(self, self:GetParent().data)
    end, L.ML_GIVE_TIP)
    row.give:SetPoint("RIGHT", row, "RIGHT", -4, 0)
    row.call = ns.NewButton(row, L.ML_CALL, 52, function(self, button)
        local data = self:GetParent().data
        if not data then
            return
        end
        if button == "RightButton" then
            OpenCallKindMenu(self, data)
        else
            CallRoll(data, "main")
        end
    end, L.ML_CALL_TIP)
    row.call:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.call:SetPoint("RIGHT", row.give, "LEFT", -6, 0)
    return row
end

local function CreateWindow()
    frame = CreateFrame("Frame", "LootCountMasterLootFrame", UIParent)
    frame:SetSize(WIDTH, HEADER + ROW + FOOTER)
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
    table.insert(UISpecialFrames, "LootCountMasterLootFrame")   -- ESC로 닫기
    ns.Decorate(frame)
    ns.Divider(frame, -HEADER + 3)

    ui.title = ns.NewText(frame, 14, 1, 0.82, 0)
    ui.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    ui.title:SetText(L.ML_TITLE)
    ui.close = ns.NewButton(frame, "X", 20, function()
        frame:Hide()
    end, { L.ML_CLOSE })
    ui.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)

    for index = 1, MAX_ROWS do
        rows[index] = NewRow(index)
    end

    -- 주사위 판 승자가 바뀌면 바로 보이도록 보이는 동안 1초마다 다시 그린다.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed >= 1 then
            elapsed = 0
            RefreshWindow()
        end
    end)
    if ns.DockRegister then
        ns.DockRegister("masterLoot", frame, 1, PlaceFrame, false, L.ML_TITLE)   -- 본 창 오른쪽에 붙는다(Dock.lua)
    end
end

RefreshWindow = function()
    if not (frame and frame:IsShown()) then
        return
    end
    local items = LootItems()
    if #items == 0 then
        frame:Hide()                  -- 전리품 창이 닫혔거나 나눌 템을 다 나눴다
        return
    end
    local visible = math.min(#items, MAX_ROWS)
    for index, row in ipairs(rows) do
        local item = index <= visible and items[index] or nil
        row.data = item
        if item then
            local _, _, _, _, icon = GetItemInfoInstant(item.id)
            row.icon:SetTexture(icon or 134400)
            row.link:SetText(item.link)
            row.info:SetText(InfoText(item))
            row.stripe:SetShown(index % 2 == 0)
            row:Show()
        else
            row:Hide()
        end
    end
    frame:SetHeight(HEADER + visible * ROW + FOOTER)
end

local function ShowWindow()
    if not frame then
        CreateWindow()
    end
    frame:Show()
    RefreshWindow()
end

-- 전리품 담당자로 그 템을 나누는 중인지(공장 보관, 2026-12-03): 그 템이 받을 사람이 있는 칸(나눌 칸)이던 창이
-- 열려 있거나, 그 창이 닫힌 지 HOLD_GRACE초 안이면 그렇다. 템을 얻은 줄이 창이 닫힌 뒤에 올 수 있어서다.
-- 코드 검토 뒤 그 창의 나눌 칸이던 템만 본다(등급 아래라 저절로 얻은 템까지 보관하지 않게).
-- LootCount.lua AddLoot가 공격대 기록에서 내가 얻은 템을 보관할지 정할 때 쓴다.
-- 모의 시험: tests/LootCount/test_raid_count.py (master_looting)
local HOLD_GRACE = 15
local looterOpen, looterClosedAt, looterIDs = false, nil, {}

local events = CreateFrame("Frame")
events:RegisterEvent("LOOT_OPENED")
events:RegisterEvent("LOOT_SLOT_CLEARED")
events:RegisterEvent("LOOT_CLOSED")
events:SetScript("OnEvent", function(_, event)
    local db = ns.GetDB()
    if not db then
        return
    end
    if event == "LOOT_CLOSED" then
        if looterOpen then
            looterClosedAt = GetTime()
        end
        looterOpen = false
        if frame then
            frame:Hide()
        end
    elseif event == "LOOT_OPENED" then
        local items = LootItems()
        looterOpen = #items > 0
        if looterOpen then
            looterIDs = {}
            for _, item in ipairs(items) do
                if item.id then
                    looterIDs[item.id] = true
                end
            end
        end
        if db.masterLootPopup ~= false and looterOpen then
            ShowWindow()
        end
    else
        RefreshWindow()
    end
end)

ns.MasterLooting = function(id)
    if not (id and looterIDs[id]) then
        return false
    end
    return looterOpen or (looterClosedAt ~= nil and GetTime() - looterClosedAt <= HOLD_GRACE)
end

-------------------------------------------------------------------------------
-- LootCount.lua와 잇는 곳
-------------------------------------------------------------------------------
ns.ToggleMasterLoot = function()
    if frame and frame:IsShown() then
        frame:Hide()
        return
    end
    if #LootItems() == 0 then
        ns.Say(L.ML_NO_LOOT)
        return
    end
    ShowWindow()
end

-- /득 테스트: 이 클라이언트에 전리품 담당자 기능이 있는지만 알린다(전리품 창은 테스트로 만들 수 없다).
ns.onTest = ns.onTest or {}
table.insert(ns.onTest, function()
    local available = GiveMasterLoot and GetMasterLootCandidate
    print("    " .. (available and L.ML_TEST_API_YES or L.ML_TEST_API_NO))
end)

ns.slash = ns.slash or {}
ns.slash["나누기"] = ns.ToggleMasterLoot
ns.slash.ml = ns.ToggleMasterLoot
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 나누기", en = "/lootledger ml", key = "HELP_MASTER_LOOT" })

ns.onLoaded = ns.onLoaded or {}
table.insert(ns.onLoaded, function(db)
    if db.masterLootPopup == nil then
        db.masterLootPopup = true
    end
end)

-- 설정 > 애드온 > Loot Ledger > 전리품 나누기
ns.onSettings = ns.onSettings or {}
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_ML_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_ML_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_ML_ABOUT)

    local popup = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    popup:SetSize(26, 26)
    popup:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -14)
    popup:SetScript("OnClick", function(self)
        db.masterLootPopup = self:GetChecked() and true or false
    end)
    local popupLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    popupLabel:SetPoint("LEFT", popup, "RIGHT", 4, 0)
    popupLabel:SetText(L.SETTINGS_ML_POPUP)

    local notes = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    notes:SetPoint("TOPLEFT", popup, "BOTTOMLEFT", 4, -12)
    notes:SetJustifyH("LEFT")
    notes:SetSpacing(3)
    notes:SetTextColor(0.7, 0.7, 0.7)
    notes:SetText(L.SETTINGS_ML_NOTES)

    local reset = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("TOPLEFT", notes, "BOTTOMLEFT", 0, -16)
    reset:SetText(L.SETTINGS_ML_RESET)
    reset:SetScript("OnClick", function()
        db.masterLootPosition = nil
        if frame then
            PlaceFrame()
        end
        if ns.DockReset then
            ns.DockReset("masterLoot")        -- 처음 자리 = 본 창 오른쪽에 다시 붙이기
        end
        ns.Say(L.ML_POSITION_RESET)
    end)

    popup:SetChecked(db.masterLootPopup ~= false)
    page:SetScript("OnShow", function()
        popup:SetChecked(db.masterLootPopup ~= false)
    end)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_ML_NAME)
end)
