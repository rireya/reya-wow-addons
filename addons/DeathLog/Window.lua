-- Death Log 창: 죽음 하나를 크게 보여 준다(설계: docs/DeathLog/plans/2026-11-30-death-log-window-design.md).
--   위쪽 줄: 때와 곳, 몇 번째 기록인지. 누르면 최근 죽음 메뉴가 뜨고, 창 위에서 휠을 굴리면 앞뒤로 넘긴다.
--   마지막 공격: 새것부터 5개(피해 -, 치유 초록 +, 죽기 몇 초 전). 근처 적: 나를 노린 사람 먼저, 죽인 사람 표시.
-- 플레이어와 얽힌 죽음이면 저절로 뜬다: 근처 적이 있었으면 죽자마자, 아니면 죽음 기록이 플레이어 죽음으로 나올 때.
-- 기록 쪽(DeathLog.lua)이 ns.OnDeathSaved, ns.OnRecapDone을 부르고, 슬래시 명령이 ns.ToggleWindow, ns.ShowDeathAt을 부른다.
-- 모의 시험: tests/DeathLog/test_window.py (함수 이름과 갈래가 같다).
local _, ns = ...
local L = ns.L

local WIDTH, INSET, ROW = 416, 12, 18
-- 창 높이 = TOP + 구역 이름 줄 + 공격 줄들 + 구역 사이 + 구역 이름 줄 + 적 줄들 + BOTTOM (모의와 같아야 한다)
local TOP, SECTION, GAP, BOTTOM = 52, 20, 12, 10
local TOP_RULE = -46        -- 고르기 줄 아래 구분선
local EMPTY_HEIGHT = 48     -- 기록이 하나도 없을 때(제목과 안내 한 줄)
local MAX_HIT_ROWS, MAX_ENEMY_ROWS = 5, 10
-- 메뉴가 이보다 길면 스크롤한다(포에버에서 BugSack, DBM-GUI, EllesmereUIBags, ForeverCore가 SetScrollMode를 쓴다).
local MENU_ROWS, MENU_ROW_HEIGHT = 20, 20
-- 칸: x는 창 왼쪽 끝에서 잰 왼쪽, RIGHT는 오른쪽 맞춤 칸의 오른쪽 끝.
-- 2026-11-30 tools/textwidth.py로 잼(한국어 글꼴): "-12,345" 51/64, "12.0초" 36/44, "죽기 전" 32/44,
-- "사악한 일격 (넘침 1,320) · Arden Vale" 216/264, "죽임 · 나를 노림" 84/120.
-- 2026-12-03 검토 뒤: "100/100" 49/56(48이면 103%), "123초" 32/44("123.4초"는 99%라 100초부터 정수로 쓴다).
local HIT_NAME_X, HIT_NAME_W = 20, 264
local HIT_AMOUNT_RIGHT, HIT_AMOUNT_W = 352, 64
local HIT_AGO_RIGHT, HIT_AGO_W = 404, 44
local ENEMY_NAME_X, ENEMY_NAME_W = 20, 128
local ENEMY_INFO_X, ENEMY_INFO_W = 152, 128
local ENEMY_STATUS_RIGHT, ENEMY_STATUS_W = 404, 120
local COUNT_W = 56
-- 죽기 전 초가 이만큼부터는 정수로 쓴다("%.1f"로 100.0이 되는 때부터).
local LONG_AGO = 99.95
-- 처음 자리: 화면 왼쪽 위. 가운데 위에 뜨는 부활 창과 겹치지 않게.
local DEFAULT_POSITION = { point = "TOPLEFT", relPoint = "TOPLEFT", x = 40, y = -220 }
local FONT = GameFontNormal:GetFont() or STANDARD_TEXT_FONT
local COLORS = {
    white = { 1, 1, 1 }, gray = { 0.6, 0.6, 0.6 }, red = { 1, 0.35, 0.35 }, guild = { 0.25, 1, 0.25 },
    gold = { 1, 0.82, 0 }, label = { 0.55, 0.55, 0.55 }, heal = { 0.4, 0.9, 0.4 }, info = { 0.8, 0.8, 0.8 },
}

local frame
local ui = { hits = {}, enemies = {} }
-- 창에 보이는 죽음(표). 새 죽음이 앞에 들어오면 번호가 밀리므로 번호가 아니라 표로 기억한다.
local shown
-- 창에 띄운 죽음(저절로든 /죽음으로든): 사용자가 본 뒤 닫았으면 같은 죽음의 기록이 들어와도 다시 띄우지 않는다.
local opened = setmetatable({}, { __mode = "k" })
-- 창을 만들다 오류가 났으면 다시 만들지 않는다(반쯤 만든 창을 보이지 않게).
local broken = false

local function Deaths()
    return DeathLogDB and DeathLogDB.deaths or {}
end

local function IndexOf(death)
    for index, other in ipairs(Deaths()) do
        if other == death then
            return index
        end
    end
    return nil
end

-------------------------------------------------------------------------------
-- 판단과 글 (모의 시험과 같은 갈래)
-------------------------------------------------------------------------------

-- 휠: 위로(+1) 굴리면 새것(번호가 작아짐), 아래로(-1) 굴리면 옛것. 끝에서 멈춘다.
local function Step(index, delta, count)
    if count == 0 then
        return nil
    end
    return math.min(math.max((index or 1) - delta, 1), count)
end

-- 죽기 몇 초 전인지: 가장 새 줄의 시각에서 뺀다(EllesmereUI도 같은 셈을 초로 보인다).
-- 2026-12-03 저장 파일로 확인: 시각은 time()과 같은 시계(초, 소수점 아래는 밀리초)다.
local function AgoText(hit, newest)
    if type(hit.timestamp) ~= "number" or type(newest) ~= "number" then
        return nil
    end
    local ago = math.max(newest - hit.timestamp, 0)
    if ago >= LONG_AGO then
        return L.AGO_LONG:format(math.floor(ago + 0.5))
    end
    return L.AGO:format(ago)
end

local function AmountText(hit)
    if type(hit.amount) ~= "number" then
        return nil
    end
    return (ns.IsHeal(hit) and "+" or "-") .. ns.Commas(math.abs(hit.amount))
end

-- 공격 이름 칸: 기술 이름, 마지막 일격이면 넘친 피해, 때린 사람 이름이 읽히면 그 이름
local function HitLabel(hit, killing)
    local text = ns.HitName(hit)
    if killing and type(hit.overkill) == "number" and hit.overkill > 0 then
        text = text .. " (" .. L.OVERKILL:format(ns.Commas(hit.overkill)) .. ")"
    end
    local source = ns.Word(hit.sourceName)
    if source then
        text = text .. " · " .. source
    end
    return text
end

-- 마지막 일격의 때린 사람과 GUID나 "이름 성"이 같은 근처 적의 번호
local function KillerIndex(death)
    local hit = ns.KillingHit(death)
    if not hit then
        return nil
    end
    local guid, source = ns.Word(hit.sourceGUID), ns.Word(hit.sourceName)
    if not (guid or source) then
        return nil
    end
    for index, e in ipairs(death.enemies or {}) do
        if (guid and e.guid == guid) or (source and source == ns.FullName(e)) then
            return index
        end
    end
    return nil
end

-- 근처 적 줄의 오른쪽 칸 글과, 붉게 칠할지
local function EnemyStatus(e, isKiller)
    local parts = {}
    if isKiller then
        table.insert(parts, L.KILLER)
    end
    if e.onMeAgo then
        table.insert(parts, L.ON_ME)
    end
    if #parts > 0 then
        return table.concat(parts, " · "), true
    end
    return L.SEEN_AGO:format(e.ago or 0), false
end

-- "도적 60 <새벽빛>"
local function EnemyInfo(e)
    local parts = {}
    if e.class then
        table.insert(parts, e.class)
    end
    table.insert(parts, ns.LevelText(e.level))
    if e.guild then
        table.insert(parts, "<" .. e.guild .. ">")
    end
    return table.concat(parts, " ")
end

-- 빈 구역도 안내 한 줄을 둔다.
local function WindowHeight(hitCount, enemyCount)
    return TOP + SECTION + math.max(hitCount, 1) * ROW + GAP + SECTION + math.max(enemyCount, 1) * ROW + BOTTOM
end

-- 공격 줄 대신 보일 안내: 아직 읽는 중이면 "읽는 중…", 못 읽었으면 까닭(noEntry, secret, lost 등).
-- 마지막 시도에서 숨김 칸만 받은 기록(secret)은 줄을 "알 수 없는 공격"으로 늘어놓지 않고 까닭을 보인다.
local function HitsNote(death)
    if death.recap == "ok" and death.hits and #death.hits > 0 then
        return nil
    end
    if death.recap == nil then
        return L.READING
    end
    return L.HITS_NONE:format(tostring(death.recap))
end

-- 그릴 공격 줄 수(안내를 보이면 0). 창 높이도 이 수로 잰다.
local function HitRows(death)
    if HitsNote(death) then
        return 0
    end
    return math.min(#(death.hits or {}), MAX_HIT_ROWS)
end

local function OpensAtDeath(death, notify)
    return notify == true and #(death.enemies or {}) > 0
end

-- newest: 이 죽음이 가장 새 죽음인지. 부활해서 또 죽었으면 늦게 온 옛 기록이 새 죽음을 밀어내지 않는다.
local function OpensAfterRecap(death, notify, already, newest)
    return notify == true and not already and newest and ns.IsPlayerDeath(death)
end

-- 근처 적 툴팁 줄: { 글, 색 이름 }. class는 직업 색으로 칠한다.
local function EnemyTipLines(e, isKiller)
    local lines = { { ns.FullName(e), "class" } }
    local who = {}
    if e.race then
        table.insert(who, e.race)
    end
    if e.class then
        table.insert(who, e.class)
    end
    table.insert(who, L.TIP_LEVEL:format(ns.LevelText(e.level)))
    table.insert(lines, { table.concat(who, " · "), "white" })
    if e.guild then
        table.insert(lines, { "<" .. e.guild .. ">", "guild" })
    end
    table.insert(lines, { L.DETAIL_SEEN:format(e.ago or 0), "gray" })
    if e.onMeAgo then
        table.insert(lines, { L.DETAIL_ON_ME:format(e.onMeAgo), "red" })
    end
    if e.targeted then
        table.insert(lines, { L.DETAIL_TARGETED, "gray" })
    end
    if isKiller then
        table.insert(lines, { L.TIP_KILLER, "red" })
    end
    return lines
end

-- "11/29 14:32 · 엘윈 숲 · 골드샤이어"
local function DeathLabel(death)
    local where = ns.Place(death)
    return date("%m/%d %H:%M", death.at) .. (where ~= "" and (" · " .. where) or "")
end

-- 메뉴에 붙이는 근처 적 요약: "적 3명, Arden Vale 나를 노림"
local function EnemySummary(death)
    local enemies = death.enemies or {}
    if #enemies == 0 then
        return L.LIST_NO_ENEMY
    end
    local text = L.LIST_ENEMIES:format(#enemies)
    local first = enemies[1]
    if first.onMeAgo then
        text = text .. ", " .. L.LIST_ON_ME:format(ns.ClassColored(first, ns.FullName(first)))
    end
    return text
end

local function MenuLabel(index, death)
    return index .. ". " .. DeathLabel(death) .. " · " .. EnemySummary(death)
end

-------------------------------------------------------------------------------
-- 창 만들기 (바탕, 글, 단추는 Loot Ledger와 같은 모양)
-------------------------------------------------------------------------------

local function NewText(parent, size, color)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, size, "")
    local c = COLORS[color or "white"]
    text:SetTextColor(c[1], c[2], c[3])
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

local function SetColor(text, color)
    local c = COLORS[color]
    text:SetTextColor(c[1], c[2], c[3])
end

local function HideTooltip()
    GameTooltip:Hide()
end

-- lines: 첫 줄은 제목, 나머지는 한 줄씩
local function ShowTip(owner, lines, anchor)
    GameTooltip:SetOwner(owner, anchor or "ANCHOR_TOP")
    GameTooltip:SetText(lines[1], 1, 1, 1)
    for index = 2, #lines do
        GameTooltip:AddLine(lines[index], 0.8, 0.8, 0.8)
    end
    GameTooltip:Show()
end

local function ShowEnemyTip(owner, e, isKiller)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    for index, line in ipairs(EnemyTipLines(e, isKiller)) do
        local text, color = line[1], line[2]
        if color == "class" then
            text, color = ns.ClassColored(e, text), "white"
        end
        local c = COLORS[color]
        if index == 1 then
            GameTooltip:SetText(text, c[1], c[2], c[3])
        else
            GameTooltip:AddLine(text, c[1], c[2], c[3])
        end
    end
    GameTooltip:Show()
end

-- 창 바탕과 1픽셀 테두리
local function Decorate(target)
    local background = target:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(0.05, 0.05, 0.06, 0.92)
    for _, side in ipairs({ "TOP", "BOTTOM", "LEFT", "RIGHT" }) do
        local line = target:CreateTexture(nil, "BORDER")
        line:SetColorTexture(0.3, 0.3, 0.32, 1)
        if side == "TOP" or side == "BOTTOM" then
            line:SetPoint(side .. "LEFT")
            line:SetPoint(side .. "RIGHT")
            line:SetHeight(1)
        else
            line:SetPoint("TOP" .. side)
            line:SetPoint("BOTTOM" .. side)
            line:SetWidth(1)
        end
    end
end

local function NewDivider()
    local line = frame:CreateTexture(nil, "BORDER")
    line:SetColorTexture(0.3, 0.3, 0.32, 1)
    line:SetHeight(1)
    return line
end

local function PlaceDivider(line, y)
    line:ClearAllPoints()
    line:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
    line:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, y)
end

-- 창 왼쪽 위에서 x, y(아래로 음수)에 둔다. PlaceRight는 오른쪽 끝을 right에 맞춘다.
local function Put(region, x, y)
    region:ClearAllPoints()
    region:SetPoint("TOPLEFT", frame, "TOPLEFT", x, y)
end

local function PutRight(region, right, y)
    region:ClearAllPoints()
    region:SetPoint("TOPRIGHT", frame, "TOPLEFT", right, y)
end

local function NewButton(parent, label, width, onClick, tooltip)
    local button = CreateFrame("Button", nil, parent)
    button:SetSize(width, 18)
    local background = button:CreateTexture(nil, "BACKGROUND")
    background:SetAllPoints()
    background:SetColorTexture(1, 1, 1, 0.08)
    local highlight = button:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.15)
    button.text = NewText(button, 11)
    button.text:SetPoint("CENTER")
    button.text:SetJustifyH("CENTER")
    button.text:SetText(label)
    button:SetScript("OnClick", onClick)
    if tooltip then
        button:SetScript("OnEnter", function(self)
            ShowTip(self, tooltip)
        end)
        button:SetScript("OnLeave", HideTooltip)
    end
    return button
end

local function PlaceFrame()
    local position = DeathLogDB.position or DEFAULT_POSITION
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

-- 왼쪽 위를 기준으로 저장해서, 높이가 바뀌어도 위쪽 끝이 그대로다.
local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    DeathLogDB.position = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    PlaceFrame()
    frame:SetUserPlaced(false)    -- 자리는 이 애드온이 저장한다
end

local Refresh

local function ShowIndex(index)
    local death = Deaths()[index]
    if death then
        shown = death
        Refresh()
    end
end

local function Wheel(_, delta)
    local index = Step(shown and IndexOf(shown), delta, #Deaths())
    if index then
        ShowIndex(index)
    end
end

local function OpenDeathMenu(owner)
    local deaths = Deaths()
    if #deaths == 0 or not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.MENU_TITLE)
        if #deaths > MENU_ROWS and root.SetScrollMode then
            root:SetScrollMode(MENU_ROWS * MENU_ROW_HEIGHT)
        end
        for index, death in ipairs(deaths) do
            root:CreateRadio(MenuLabel(index, death), function()
                return shown == death
            end, function()
                shown = death
                Refresh()
                return MenuResponse and MenuResponse.Close
            end)
        end
    end)
end

local function NewHitRow()
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDTH - 2 * INSET, ROW)
    row.name = NewText(row, 12)
    row.name:SetPoint("LEFT", row, "LEFT", HIT_NAME_X - INSET, 0)
    row.name:SetWidth(HIT_NAME_W)
    row.amount = NewText(row, 12)
    row.amount:SetJustifyH("RIGHT")
    row.amount:SetPoint("RIGHT", row, "LEFT", HIT_AMOUNT_RIGHT - INSET, 0)
    row.amount:SetWidth(HIT_AMOUNT_W)
    row.ago = NewText(row, 11, "gray")
    row.ago:SetJustifyH("RIGHT")
    row.ago:SetPoint("RIGHT", row, "LEFT", HIT_AGO_RIGHT - INSET, 0)
    row.ago:SetWidth(HIT_AGO_W)
    return row
end

-- 적 줄: 마우스를 올리면 툴팁. 휠은 휠을 받지 않는 프레임을 지나 창으로 가지만(EllesmereUIMinimap이 그렇게 쓴다),
-- Loot Ledger 줄처럼 여기서도 받아 둔다. 해는 없다.
local function NewEnemyRow()
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(WIDTH - 2 * INSET, ROW)
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.06)
    row:SetScript("OnEnter", function(self)
        if self.enemy then
            ShowEnemyTip(self, self.enemy, self.isKiller)
        end
    end)
    row:SetScript("OnLeave", HideTooltip)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", Wheel)
    row.name = NewText(row, 12)
    row.name:SetPoint("LEFT", row, "LEFT", ENEMY_NAME_X - INSET, 0)
    row.name:SetWidth(ENEMY_NAME_W)
    row.info = NewText(row, 12, "info")
    row.info:SetPoint("LEFT", row, "LEFT", ENEMY_INFO_X - INSET, 0)
    row.info:SetWidth(ENEMY_INFO_W)
    row.status = NewText(row, 12, "gray")
    row.status:SetJustifyH("RIGHT")
    row.status:SetPoint("RIGHT", row, "LEFT", ENEMY_STATUS_RIGHT - INSET, 0)
    row.status:SetWidth(ENEMY_STATUS_W)
    return row
end

local function CreateWindow()
    frame = CreateFrame("Frame", "DeathLogFrame", UIParent)
    frame:SetSize(WIDTH, EMPTY_HEIGHT)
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
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", Wheel)
    frame:Hide()
    table.insert(UISpecialFrames, "DeathLogFrame")   -- Esc로 닫기
    Decorate(frame)
    ui.topRule = NewDivider()
    PlaceDivider(ui.topRule, TOP_RULE)
    ui.midRule = NewDivider()

    ui.title = NewText(frame, 14, "gold")
    ui.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    ui.title:SetText(L.TITLE)
    ui.close = NewButton(frame, "X", 20, function()
        frame:Hide()
    end, L.CLOSE)
    ui.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)

    -- 고르기 줄: 누르면 최근 죽음 메뉴(Loot Ledger 기록 고르기와 같다). 끌면 창이 움직인다.
    ui.pick = CreateFrame("Button", nil, frame)
    ui.pick:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -24)
    ui.pick:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -24)
    ui.pick:SetHeight(18)
    ui.pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ui.pick:RegisterForDrag("LeftButton")
    ui.arrow = ui.pick:CreateTexture(nil, "ARTWORK")
    ui.arrow:SetSize(13, 9)
    ui.arrow:SetPoint("LEFT", ui.pick, "LEFT", 3, 0)
    ui.arrow:SetAtlas("UI-HUD-ActionBar-PageDownArrow-Up")    -- Loot Ledger와 같은 아틀라스(엘스미어가 포에버에서 쓴다)
    local highlight = ui.pick:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    ui.pickText = NewText(ui.pick, 12)
    ui.pickText:SetPoint("LEFT", ui.pick, "LEFT", 20, 0)
    ui.pickText:SetWidth(WIDTH - 12 - 20 - COUNT_W - 8)
    ui.count = NewText(ui.pick, 11, "gray")
    ui.count:SetJustifyH("RIGHT")
    ui.count:SetPoint("RIGHT", ui.pick, "RIGHT", -4, 0)
    ui.count:SetWidth(COUNT_W)
    ui.pick:SetScript("OnClick", function(self)
        HideTooltip()                     -- 툴팁이 메뉴를 가리지 않게(GameRolls.lua와 같다)
        ns.Guarded("window", OpenDeathMenu, self)
    end)
    ui.pick:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    ui.pick:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    ui.pick:EnableMouseWheel(true)
    ui.pick:SetScript("OnMouseWheel", Wheel)
    ui.pick:SetScript("OnEnter", function(self)
        local lines = {}
        for _, line in ipairs(L.TIP_PICK) do
            table.insert(lines, line)
        end
        table.insert(lines, L.KEEPS:format(ns.MAX_DEATHS))
        ShowTip(self, lines, "ANCHOR_BOTTOM")
    end)
    ui.pick:SetScript("OnLeave", HideTooltip)

    -- 마지막 공격 구역
    ui.hitsHead = NewText(frame, 12, "gold")
    ui.hitsHead:SetText(L.HITS_HEAD)
    ui.colAmount = NewText(frame, 10, "label")
    ui.colAmount:SetJustifyH("RIGHT")
    ui.colAmount:SetWidth(HIT_AMOUNT_W)
    ui.colAmount:SetText(L.COL_AMOUNT)
    ui.colAgo = NewText(frame, 10, "label")
    ui.colAgo:SetJustifyH("RIGHT")
    ui.colAgo:SetWidth(HIT_AGO_W)
    ui.colAgo:SetText(L.COL_AGO)
    ui.hitsNote = NewText(frame, 12, "gray")
    ui.hitsNote:SetWidth(WIDTH - HIT_NAME_X - INSET)
    for index = 1, MAX_HIT_ROWS do
        ui.hits[index] = NewHitRow()
    end
    -- 근처 적 구역
    ui.enemiesHead = NewText(frame, 12, "gold")
    ui.enemiesNote = NewText(frame, 12, "gray")
    ui.enemiesNote:SetWidth(WIDTH - ENEMY_NAME_X - INSET)
    ui.enemiesNote:SetText(L.NO_ENEMY)
    for index = 1, MAX_ENEMY_ROWS do
        ui.enemies[index] = NewEnemyRow()
    end
end

-------------------------------------------------------------------------------
-- 그리기
-------------------------------------------------------------------------------

local function DrawEmpty()
    ui.pick:EnableMouse(false)            -- 고를 것이 없다(GameRolls.lua와 같다). 끌기와 휠은 창이 받는다.
    ui.arrow:Hide()
    ui.pickText:SetText(L.LIST_EMPTY)
    SetColor(ui.pickText, "gray")
    ui.count:SetText("")
    for _, region in ipairs({ ui.topRule, ui.midRule, ui.hitsHead, ui.colAmount, ui.colAgo, ui.hitsNote,
            ui.enemiesHead, ui.enemiesNote }) do
        region:Hide()
    end
    for _, row in ipairs(ui.hits) do
        row:Hide()
    end
    for _, row in ipairs(ui.enemies) do
        row.enemy = nil
        row:Hide()
    end
    frame:SetHeight(EMPTY_HEIGHT)
end

local function DrawHits(death, y)
    local hits = death.hits or {}
    local killing = ns.KillingHit(death)
    local newest = hits[1] and hits[1].timestamp
    local note = HitsNote(death)
    local rows = HitRows(death)
    Put(ui.hitsHead, INSET, y - 3)
    ui.hitsHead:Show()
    PutRight(ui.colAmount, HIT_AMOUNT_RIGHT, y - 5)
    PutRight(ui.colAgo, HIT_AGO_RIGHT, y - 5)
    ui.colAmount:SetShown(note == nil)
    ui.colAgo:SetShown(note == nil)
    y = y - SECTION
    if note then
        ui.hitsNote:SetText(note)
        Put(ui.hitsNote, HIT_NAME_X, y - 3)
        ui.hitsNote:Show()
    else
        ui.hitsNote:Hide()
    end
    for index, row in ipairs(ui.hits) do
        local hit = index <= rows and hits[index]
        if hit then
            local heal = ns.IsHeal(hit)
            row.name:SetText(HitLabel(hit, hit == killing))
            SetColor(row.name, heal and "heal" or hit == killing and "red" or "white")
            row.amount:SetText(AmountText(hit) or "")
            SetColor(row.amount, heal and "heal" or "white")
            row.ago:SetText(AgoText(hit, newest) or "")
            Put(row, INSET, y - (index - 1) * ROW)
            row:Show()
        else
            row:Hide()
        end
    end
    return y - math.max(rows, 1) * ROW
end

local function DrawEnemies(death, y)
    local enemies = death.enemies or {}
    local killer = KillerIndex(death)
    ui.enemiesHead:SetText(L.ENEMIES_HEAD:format(#enemies))
    Put(ui.enemiesHead, INSET, y - 3)
    ui.enemiesHead:Show()
    y = y - SECTION
    if #enemies == 0 then
        Put(ui.enemiesNote, ENEMY_NAME_X, y - 3)
        ui.enemiesNote:Show()
    else
        ui.enemiesNote:Hide()
    end
    for index, row in ipairs(ui.enemies) do
        local e = enemies[index]
        if e then
            row.enemy, row.isKiller = e, index == killer
            row.name:SetText(ns.ClassColored(e, ns.FullName(e)))
            row.info:SetText(EnemyInfo(e))
            local status, alert = EnemyStatus(e, index == killer)
            row.status:SetText(status)
            SetColor(row.status, alert and "red" or "gray")
            Put(row, INSET, y - (index - 1) * ROW)
            row:Show()
        else
            row.enemy = nil
            row:Hide()
        end
    end
end

local function DrawDeath(death, index, count)
    ui.pick:EnableMouse(true)
    ui.arrow:Show()
    ui.pickText:SetText(DeathLabel(death))
    SetColor(ui.pickText, "white")
    ui.count:SetText(L.COUNT:format(index, count))
    ui.topRule:Show()
    local y = DrawHits(death, -TOP)
    PlaceDivider(ui.midRule, y - GAP / 2)
    ui.midRule:Show()
    DrawEnemies(death, y - GAP)
    frame:SetHeight(WindowHeight(HitRows(death), math.min(#(death.enemies or {}), MAX_ENEMY_ROWS)))
end

function Refresh()
    if not (frame and frame:IsShown()) then
        return
    end
    ns.Guarded("window", function()
        local deaths = Deaths()
        local index = shown and IndexOf(shown)
        if not index then
            shown, index = deaths[1], 1      -- 보던 죽음이 100번 밖으로 밀려났으면 가장 새것
        end
        if shown then
            DrawDeath(shown, index, #deaths)
        else
            DrawEmpty()
        end
    end)
end

local function Open(death)
    if not frame and not broken and not ns.Guarded("window", CreateWindow) then
        broken = true
        if frame then
            frame:Hide()
        end
    end
    if broken then
        ns.Say(L.NO_WINDOW)
        return
    end
    shown = death
    if death then
        opened[death] = true
    end
    frame:Show()
    Refresh()
end

-------------------------------------------------------------------------------
-- 기록 쪽과 슬래시 명령이 부르는 것
-------------------------------------------------------------------------------

-- 죽자마자: 근처에 적 플레이어가 있었으면 띄운다(다른 죽음을 보고 있었어도 바꾼다). 아니면 번호만 고친다.
function ns.OnDeathSaved(death)
    if OpensAtDeath(death, DeathLogDB.notify) then
        Open(death)
    else
        Refresh()
    end
end

-- 죽음 기록을 다 읽었을 때: 그 죽음을 보고 있으면 다시 그리고, 아직 띄운 적 없는 가장 새 플레이어 죽음이면 띄운다.
function ns.OnRecapDone(death)
    if frame and frame:IsShown() and shown == death then
        Refresh()
    elseif OpensAfterRecap(death, DeathLogDB.notify, opened[death], Deaths()[1] == death) then
        Open(death)
    end
end

-- /죽음: 열려 있으면 닫고, 닫혀 있으면 가장 새 죽음으로 연다(기록이 없으면 빈 창).
function ns.ToggleWindow()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        Open(Deaths()[1])
    end
end

-- /죽음 번호: 그 기록을 창에서 연다. 없는 번호면 false.
function ns.ShowDeathAt(index)
    local death = Deaths()[index]
    if not death then
        return false
    end
    Open(death)
    return true
end
