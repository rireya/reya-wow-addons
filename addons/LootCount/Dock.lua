-- Loot Ledger · 붙는 창: 전리품 나누기·주사위·전리품 주사위·선입·정산 창을 본 창 오른쪽에 위에서부터 쌓는다
-- (본 창 개편 B안 2단계, 2026-11-23. 설계: docs\plans\2026-11-23-main-window-redesign-design.md).
-- 순서(위에서 아래): 전리품 나누기, 주사위, 전리품 주사위, 선입, 정산. 첫 창은 본 창 오른쪽 위(+4),
-- 다음 창은 앞 창 바로 아래(6 띄움). 화면 아래(20 남김)를 넘으면 앞 줄에서 가장 넓은 창 오른쪽에 새 줄.
-- 창이 열리고 닫힐 때, 본 창이 열리고 닫힐 때, 본 창을 옮긴 뒤 자리를 다시 맞춘다. 본 창을 끌면 붙은
-- 창도 같이 움직인다(본 창에 앵커를 건다).
-- 끌면 떨어진다(그 창의 StartMoving에 건다: 창 머리의 다른 단추로 끌어도 같다). 떨어진 창은 그 창이
-- 저장한 자리에 있다. 창 빈 곳을 우클릭하면 "본 창에 붙이기" 또는 "떼어 두기"(따로 둔 자리로).
-- 설정의 "창 위치 처음으로"는 다시 붙인다(ns.DockReset). 떼어 둔 창은 LootCountDB.undocked[이름].
-- 선입 칸은 본 창의 자식이라 본 창과 함께 열리고 닫히며 떼지 않는다(fixed).
-- LootCount.lua가 ns로 내보낸 함수(ns.MainFrame, ns.GetDB)를 쓴다. 다른 파일이 창을 만든 뒤 DockRegister를 부른다.
-- In-game text: English by default, Korean on a koKR client.
local _, ns = ...
local L = ns.L

local GAP = 6                         -- 위아래 창 사이
local SIDE = 4                        -- 본 창(또는 앞 줄)과 옆 줄 사이
local BOTTOM_MARGIN = 20              -- 화면 아래에 남길 여유(넘으면 새 줄)

local EN = {
    DOCK_ATTACH = "Attach to the main window",
    DOCK_DETACH = "Detach (back to its own spot)",
}
local KO = {
    DOCK_ATTACH = "본 창에 붙이기",
    DOCK_DETACH = "떼어 두기 (따로 둔 자리로)",
}
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local entries = {}                    -- { key, frame, order, place, fixed, title }
local busy = false                    -- 자리 맞추는 도중에 다시 부르지 않게
local hookedMain = false

local function Undocked()
    local db = ns.GetDB()
    if not db then
        return {}
    end
    db.undocked = db.undocked or {}
    return db.undocked
end

local function Docked(entry)
    return entry.fixed or not Undocked()[entry.key]
end

-- 보이는(붙은) 창을 순서대로 쌓는다. 본 창의 위쪽 좌표를 모르면(아직 그려진 적 없는 창) 줄을 넘기지 않는다.
local function Layout()
    if busy or not ns.MainFrame then
        return
    end
    local main = ns.MainFrame()
    if not main then
        return
    end
    busy = true
    if not hookedMain then
        hookedMain = true
        main:HookScript("OnShow", Layout)
        main:HookScript("OnHide", Layout)
    end
    local list = {}
    for _, entry in ipairs(entries) do
        if entry.frame:IsVisible() and Docked(entry) then
            table.insert(list, entry)
        end
    end
    table.sort(list, function(a, b)
        return a.order < b.order
    end)
    local top = main:GetTop()
    local x, used, widest, previous = SIDE, 0, 0, nil
    for _, entry in ipairs(list) do
        local window = entry.frame
        local height = window:GetHeight() or 0
        if previous and top and top - used - GAP - height < BOTTOM_MARGIN then
            x = x + widest + SIDE         -- 화면 아래를 넘는다: 옆에 새 줄
            used, widest, previous = 0, 0, nil
        end
        window:ClearAllPoints()
        if previous then
            window:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -GAP)
            used = used + GAP + height
        else
            window:SetPoint("TOPLEFT", main, "TOPRIGHT", x, 0)
            used = height
        end
        widest = math.max(widest, window:GetWidth() or 0)
        previous = window
    end
    busy = false
end

local function Detach(entry)
    Undocked()[entry.key] = true
    if entry.place then
        entry.place()                     -- 그 창이 저장한 자리(없으면 그 창의 처음 자리)
    end
    Layout()
end

local function Attach(entry)
    Undocked()[entry.key] = nil
    Layout()
end

local function OpenMenu(entry)
    if entry.fixed or not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(entry.frame, function(_, root)
        if entry.title then
            root:CreateTitle(entry.title)
        end
        if Docked(entry) then
            root:CreateButton(L.DOCK_DETACH, function()
                Detach(entry)
            end)
        else
            root:CreateButton(L.DOCK_ATTACH, function()
                Attach(entry)
            end)
        end
    end)
end

-------------------------------------------------------------------------------
-- 다른 파일과 잇는 곳
-------------------------------------------------------------------------------
-- 창을 다 만든 뒤(SetScript를 모두 한 뒤) 부른다. place: 떨어졌을 때 그 창의 자리 정하기(PlaceFrame).
-- fixed: 떼지 않는 창(선입 칸). title: 우클릭 메뉴 제목.
ns.DockRegister = function(key, frame, order, place, fixed, title)
    local entry = { key = key, frame = frame, order = order, place = place, fixed = fixed, title = title }
    table.insert(entries, entry)
    frame:HookScript("OnShow", Layout)
    frame:HookScript("OnHide", Layout)
    if not fixed then
        hooksecurefunc(frame, "StartMoving", function()
            if Docked(entry) then
                Undocked()[entry.key] = true  -- 끌면 떨어진다(놓은 자리는 그 창이 저장한다)
            end
        end)
        frame:HookScript("OnMouseUp", function(_, mouseButton)
            if mouseButton == "RightButton" then
                OpenMenu(entry)
            end
        end)
    end
    if frame:IsVisible() then
        Layout()
    end
end

ns.DockLayout = Layout

-- 설정의 "창 위치 처음으로": 다시 본 창에 붙인다.
ns.DockReset = function(key)
    Undocked()[key] = nil
    Layout()
end
