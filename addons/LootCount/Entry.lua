-- Loot Ledger · 던전 입장: 새 기록이 시작될 때(파티·공격대로 던전에 들어올 때, 5인 던전 초기화 판)
-- 창을 열고(설정), 작은 안내 창으로 "이전 기록에 이어서 쓸까요?"를 묻고, 미리 적어 둔 룰을 공지한다.
-- 다시 들어오기(죽고 달려오기 등)와 /reload에서는 아무것도 띄우지 않는다.
-- 이어 쓰기는 새 기록을 이전 기록에 합친다(템·사람·선입 모두 옮기고, 던전 이름은 지금 던전으로).
-- LootCount.lua가 ns로 내보낸 함수를 쓴다(그 파일 끝의 내보내기 참고).
local _, ns = ...
local L = ns.L

local PROMPT_WIDTH = 380
local PROMPT_SECONDS = 60
local MESSAGE_BYTES = 240

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    ENTRY_NEW = "Started a new record.",
    ENTRY_ASK = "Continue the earlier record instead?\n%s · %d won",
    ENTRY_CONTINUE = "Continue",
    ENTRY_CONTINUE_TIP = "Merge this run into the earlier record.",
    ENTRY_KEEP = "Keep new",
    ENTRY_RULES = "Post rules",
    ENTRY_RULES_DONE = "Posted",
    ENTRY_CLOSE = "Close",
    ENTRY_CONTINUED = "Continuing the earlier record: %s",
    RULES_EMPTY = "No rules text yet (Settings > AddOns > %s).",
    RULES_IN_COMBAT = "Post the rules after combat.",
    MENU_RULES = "Post rules",
    HELP_RULES = "Post the saved rules text to group chat",
    RULES_DEFAULT = "1. BoE items: everyone may roll (doesn't count as a win)\n"
        .. "2. Reserved items go to the reserver (don't count) · other BoP items: only those who need it roll, fewest wins first\n"
        .. "3. Roll ties are all out · no limit on rolls per boss\n"
        .. "4. Recipes: only those who can learn it now press Need, everyone else Greed (not counted)\n"
        .. "5. Leftover items: rolled among no-loot players after the run (everyone if none)",
    -- 바로 앞의 기본 룰(5줄, 선입이 2번 뒤쪽에 있던 것)
    RULES_OLD_FIVE = "1. BoE items: anyone may roll (doesn't count as a win)\n"
        .. "2. BoP items: only those who need it roll, fewest wins first · reserved items go to the reserver (don't count)\n"
        .. "3. Roll ties are all out · no limit on rolls per boss\n"
        .. "4. Recipes: those who can learn it now first (not counted)\n"
        .. "5. Leftover items: rolled among no-loot players after the run (everyone if none)",
    -- 바로 앞의 기본 룰(도안과 유찰템이 한 줄이던 4줄)
    RULES_OLD_FOUR2 = "1. BoE items: anyone may roll (doesn't count as a win)\n"
        .. "2. BoP items: only those who need it roll, fewest wins first · reserved items go to the reserver (don't count)\n"
        .. "3. Roll ties are all out · no limit on rolls per boss\n"
        .. "4. Recipes: those who can learn it now first (not counted) · leftover items: rolled among no-loot players after the run (everyone if none)",
    -- 그 전의 기본 룰(도안을 득으로 셀지 적지 않았던 4줄)
    RULES_OLD_FOUR = "1. BoE items: anyone may roll (doesn't count as a win)\n"
        .. "2. BoP items: only those who need it roll, fewest wins first · reserved items go to the reserver (don't count)\n"
        .. "3. Roll ties are all out · no limit on rolls per boss\n"
        .. "4. Recipes: those who can learn it now first · leftover items: rolled among no-loot players after the run (everyone if none)",
    -- 예전 기본 룰(손대지 않은 채 저장돼 있으면 불러올 때 위의 새 기본 룰로 바꾼다)
    RULES_OLD = "Party loot: BoE items are free roll\n"
        .. "BoP recipes: someone who can learn it now first, else need roll\n"
        .. "Other BoP: need roll, fewest items first (reserved items don't count)\n"
        .. "Disenchant items: rolled among players with no loot after the run\n"
        .. "No limit on rolls per boss (you may roll on several non-reserved items)",
    RULES_OLD_TIE = "Roll ties are out (if two tie for first, the next highest wins)",
    SETTINGS_ENTRY_NAME = "Entry & rules",
    SETTINGS_ENTRY_ABOUT = "What happens when your group enters a dungeon or raid\nand a new record starts.",
    SETTINGS_AUTO_OPEN = "Open the window",
    SETTINGS_AUTO_OPEN_NOTE = "Not when you run back in or /reload.",
    SETTINGS_ASK = "Show the entry prompt",
    SETTINGS_ASK_NOTE = "Lets you continue the earlier record or post the rules.",
    SETTINGS_RULES = "Rules text",
    SETTINGS_RULES_NOTE = "Each line is posted as one chat message.",
    SETTINGS_RULES_POST = "Post now",
    SETTINGS_RULES_DEFAULT = "Restore default",
    RULES_HEAD = "[Rules] ",
}
local KO = {
    ENTRY_NEW = "새 기록을 시작했습니다.",
    ENTRY_ASK = "이전 기록에 이어서 쓸까요?\n%s · 득 %d개",
    ENTRY_CONTINUE = "이어서 쓰기",
    ENTRY_CONTINUE_TIP = "이번 판을 이전 기록에 합칩니다.",
    ENTRY_KEEP = "새 기록 유지",
    ENTRY_RULES = "룰 공지",
    ENTRY_RULES_DONE = "공지함",
    ENTRY_CLOSE = "닫기",
    ENTRY_CONTINUED = "이전 기록에 이어서 씁니다: %s",
    RULES_EMPTY = "적어 둔 룰이 없습니다 (설정 > 애드온 > %s).",
    RULES_IN_COMBAT = "전투가 끝난 뒤에 공지해 주세요.",
    MENU_RULES = "룰 공지",
    HELP_RULES = "적어 둔 룰을 그룹 채팅에 공지",
    RULES_DEFAULT = "1. 착귀는 모두 입찰 (득으로 안 셈)\n"
        .. "2. 선입템은 선입한 사람 몫 (득으로 안 셈) · 선입 제외 획귀는 필요한 사람만 입찰, 득 적은 사람 우선\n"
        .. "3. 주사위 동점이면 모두 탈락 · 보스당 입찰 수 제한 없음\n"
        .. "4. 도안은 바로 배울 수 있는 사람만 입찰, 나머지는 차비 (득으로 안 셈)\n"
        .. "5. 유찰템은 던전 끝나고 무득자끼리 주사위 (없으면 모두)",
    -- 바로 앞의 기본 룰(5줄, 선입이 2번 뒤쪽에 있던 것)
    RULES_OLD_FIVE = "1. 착귀는 누구나 입찰 (득으로 안 셈)\n"
        .. "2. 획귀는 필요한 사람만 입찰, 득 적은 사람 우선 · 선입템은 선입한 사람 몫 (득으로 안 셈)\n"
        .. "3. 주사위 동점이면 모두 탈락 · 보스당 입찰 수 제한 없음\n"
        .. "4. 도안은 바로 배울 수 있는 사람 먼저 (득으로 안 셈)\n"
        .. "5. 유찰템은 던전 끝나고 무득자끼리 주사위 (없으면 모두)",
    -- 바로 앞의 기본 룰(도안과 유찰템이 한 줄이던 4줄)
    RULES_OLD_FOUR2 = "1. 착귀는 누구나 입찰 (득으로 안 셈)\n"
        .. "2. 획귀는 필요한 사람만 입찰, 득 적은 사람 우선 · 선입템은 선입한 사람 몫 (득으로 안 셈)\n"
        .. "3. 주사위 동점이면 모두 탈락 · 보스당 입찰 수 제한 없음\n"
        .. "4. 도안은 바로 배울 수 있는 사람 먼저 (득으로 안 셈) · 유찰템은 던전 끝나고 무득자끼리 주사위 (없으면 모두)",
    -- 그 전의 기본 룰(도안을 득으로 셀지 적지 않았던 4줄)
    RULES_OLD_FOUR = "1. 착귀는 누구나 입찰 (득으로 안 셈)\n"
        .. "2. 획귀는 필요한 사람만 입찰, 득 적은 사람 우선 · 선입템은 선입한 사람 몫 (득으로 안 셈)\n"
        .. "3. 주사위 동점이면 모두 탈락 · 보스당 입찰 수 제한 없음\n"
        .. "4. 도안은 바로 배울 수 있는 사람 먼저 · 유찰템은 던전 끝나고 무득자끼리 주사위 (없으면 모두)",
    -- 예전 기본 룰(손대지 않은 채 저장돼 있으면 불러올 때 위의 새 기본 룰로 바꾼다)
    RULES_OLD = "파템 착귀 올입\n"
        .. "획귀 도안 즉배자 우선 (숙련도 되어야 함). 즉배자 없을시 필요입\n"
        .. "선입 외템 필요입 저득주 (선입템은 1득 아님)\n"
        .. "뽀각템은 던전 종료 후 무득자 주사위\n"
        .. "넴드당 입찰 제한 없음. (선입외템 여러개 입찰 가능)",
    RULES_OLD_TIE = "주사위 동수 탈락 (1위가 둘이면 다음 순위가 먹음)",
    SETTINGS_ENTRY_NAME = "입장·룰 공지",
    SETTINGS_ENTRY_ABOUT = "파티·공격대로 던전에 들어가 새 기록이 시작될 때\n할 일을 정합니다.",
    SETTINGS_AUTO_OPEN = "창 열기",
    SETTINGS_AUTO_OPEN_NOTE = "다시 들어올 때와 /reload 때는 열지 않습니다.",
    SETTINGS_ASK = "입장 안내 띄우기",
    SETTINGS_ASK_NOTE = "이전 기록에 이어서 쓸지 묻고, 룰 공지 버튼을 보여 줍니다.",
    SETTINGS_RULES = "룰",
    SETTINGS_RULES_NOTE = "한 줄이 채팅 한 줄로 올라갑니다.",
    SETTINGS_RULES_POST = "지금 공지",
    SETTINGS_RULES_DEFAULT = "기본값으로",
    RULES_HEAD = "[룰] ",
}
-- 예전 기본 룰(2026-11-17~18): 처음 다섯 줄, 동수 탈락 줄을 더한 여섯 줄, 두 가지 4줄, 그리고 이전 5줄.
-- 그중 하나가 손대지 않은 채 저장돼 있으면 불러올 때 새 기본 룰로 바꾼다(아래 onLoaded).
for _, texts in ipairs({ EN, KO }) do
    texts.RULES_OLD_FULL = texts.RULES_OLD .. "\n" .. texts.RULES_OLD_TIE
end
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local prompt
local rulesBox

-------------------------------------------------------------------------------
-- 룰 공지: 적어 둔 글을 줄마다 채팅 한 줄로 올린다. 240바이트가 넘는 줄은 공백에서, 공백이 없으면
-- 글자 중간이 아닌 곳(UTF-8 경계)에서 나눈다.
-------------------------------------------------------------------------------
local function CutAt(line, limit)
    local space = line:sub(1, limit):match("^.*()%s")
    if space and space > limit / 2 then
        return space - 1, space + 1
    end
    local cut = limit
    while cut > 1 do
        local nextByte = line:byte(cut + 1)
        if not nextByte or nextByte < 0x80 or nextByte >= 0xC0 then
            break
        end
        cut = cut - 1
    end
    return cut, cut + 1
end

local function RulesLines()
    local db = ns.GetDB()
    local lines = {}
    for raw in ((db.rulesText or "") .. "\n"):gmatch("(.-)\r?\n") do
        local line = strtrim(raw)
        while #line > MESSAGE_BYTES do
            local last, rest = CutAt(line, MESSAGE_BYTES)
            table.insert(lines, strtrim(line:sub(1, last)))
            line = strtrim(line:sub(rest))
        end
        if line ~= "" then
            table.insert(lines, line)
        end
    end
    return lines
end

local function AnnounceRules()
    if InCombatLockdown() then
        ns.Say(L.RULES_IN_COMBAT)
        return false
    end
    local lines = RulesLines()
    if #lines == 0 then
        ns.Say(L.RULES_EMPTY:format(ns.TITLE))
        return false
    end
    -- 첫 줄 앞에 [룰]을 붙여 채팅에서 룰 묶음인 줄 바로 보이게 한다(이미 [ 로 시작하면 그대로 둔다).
    if not lines[1]:find("^%[") then
        lines[1] = L.RULES_HEAD .. lines[1]
    end
    ns.SendLines(lines, ns.GetTestSession() ~= nil)
    return true
end

-------------------------------------------------------------------------------
-- 이어 쓰기: 지금 기록(방금 시작한 새 기록)을 이전 기록에 합치고, 이전 기록을 지금 기록으로 되살린다.
-------------------------------------------------------------------------------
local function Merge(previous)
    local db = ns.GetDB()
    local current = db.session
    if not current or db.history[1] ~= previous then
        return
    end
    table.remove(db.history, 1)
    for key, member in pairs(current.members) do
        local old = previous.members[key]
        if not old then
            previous.members[key] = member
        else
            if member.name and (not old.name or #member.name > #old.name) then
                old.name = member.name
            end
            old.class = old.class or member.class
        end
    end
    for _, item in ipairs(current.items) do
        table.insert(previous.items, item)
    end
    previous.claims = previous.claims or {}
    for _, claim in ipairs(current.claims or {}) do
        table.insert(previous.claims, claim)
    end
    if current.rolls then                 -- GameRolls.lua의 전리품 주사위 판
        previous.rolls = previous.rolls or {}
        for _, drop in ipairs(current.rolls) do
            table.insert(previous.rolls, drop)
        end
    end
    if current.trades then                -- Trades.lua의 거래 기록
        previous.trades = previous.trades or {}
        for _, trade in ipairs(current.trades) do
            table.insert(previous.trades, trade)
        end
    end
    previous.map, previous.mapName, previous.kind = current.map, current.mapName, current.kind
    previous.copy = current.copy
    previous.lastActive = time()
    db.session = previous
    ns.ResetView()
    ns.Refresh()
    ns.Say(L.ENTRY_CONTINUED:format(previous.mapName or "?"))
end

-------------------------------------------------------------------------------
-- 입장 안내 창
-------------------------------------------------------------------------------
local function CreatePrompt()
    prompt = CreateFrame("Frame", "LootCountEntryPrompt", UIParent)
    prompt:SetSize(PROMPT_WIDTH, 100)
    prompt:SetPoint("TOP", UIParent, "TOP", 0, -120)
    prompt:SetFrameStrata("DIALOG")
    prompt:SetClampedToScreen(true)
    prompt:EnableMouse(true)
    prompt:Hide()
    ns.Decorate(prompt)

    prompt.title = ns.NewText(prompt, 13, 1, 0.82, 0)
    prompt.title:SetPoint("TOPLEFT", prompt, "TOPLEFT", 10, -9)
    prompt.title:SetWidth(PROMPT_WIDTH - 50)
    prompt.close = ns.NewButton(prompt, "X", 20, function()
        prompt:Hide()
    end, { L.ENTRY_CLOSE })
    prompt.close:SetPoint("TOPRIGHT", prompt, "TOPRIGHT", -8, -6)
    prompt.text = ns.NewText(prompt, 12)
    prompt.text:SetPoint("TOPLEFT", prompt, "TOPLEFT", 10, -32)
    prompt.text:SetWidth(PROMPT_WIDTH - 20)
    prompt.text:SetWordWrap(true)
    prompt.text:SetSpacing(3)

    prompt.continue = ns.NewButton(prompt, L.ENTRY_CONTINUE, 96, function()
        Merge(prompt.previous)
        prompt.previous = nil
        prompt:Refresh()
    end, { L.ENTRY_CONTINUE, L.ENTRY_CONTINUE_TIP })
    prompt.keep = ns.NewButton(prompt, L.ENTRY_KEEP, 96, function()
        prompt.previous = nil
        prompt:Refresh()
    end)
    prompt.rules = ns.NewButton(prompt, L.ENTRY_RULES, 84, function(self)
        if not self.posted and AnnounceRules() then
            self.posted = true
            self.text:SetText(L.ENTRY_RULES_DONE)
            self:SetAlpha(0.5)
        end
    end)
    -- 초기화: 본 창의 초기화와 같다(묻고 나서 지금 기록의 득과 전리품 주사위를 지운다. 새 기록은
    -- 만들지 않는다). 안내 창은 닫는다.
    -- 다른 버튼과 떨어지게 오른쪽 아래에 둔다.
    prompt.reset = ns.NewButton(prompt, L.btnReset, 60, function()
        prompt:Hide()
        ns.AskNew()
    end, L.tipReset)
    prompt.reset:SetPoint("BOTTOMRIGHT", prompt, "BOTTOMRIGHT", -10, 10)

    -- 묻는 것과 룰 버튼이 모두 끝나면 닫는다. 없는 버튼은 숨기고 있는 것만 왼쪽부터 늘어놓는다.
    function prompt:Refresh()
        local asking = self.previous ~= nil
        local hasRules = self.rulesWanted and not self.rules.posted
        if not asking and not hasRules then
            self:Hide()
            return
        end
        if asking then
            self.text:SetText(L.ENTRY_ASK:format(self.previous.mapName or "?", ns.CountAll(self.previous)))
        else
            self.text:SetText(L.ENTRY_NEW)
        end
        self.continue:SetShown(asking)
        self.keep:SetShown(asking)
        self.rules:SetShown(self.rulesWanted)
        local previousButton
        for _, button in ipairs({ self.continue, self.keep, self.rules }) do
            if button:IsShown() then
                button:ClearAllPoints()
                if previousButton then
                    button:SetPoint("LEFT", previousButton, "RIGHT", 6, 0)
                else
                    button:SetPoint("BOTTOMLEFT", self, "BOTTOMLEFT", 10, 10)
                end
                previousButton = button
            end
        end
        local textHeight = self.text:GetStringHeight() or 14
        self:SetHeight(32 + math.max(textHeight, 14) + 12 + 18 + 10)
    end
end

local function ShowPrompt(session, previous)
    if not prompt then
        CreatePrompt()
    end
    prompt.title:SetText(ns.TITLE .. " · " .. (session.mapName or "?"))
    prompt.previous = previous
    prompt.rulesWanted = IsInGroup() and #RulesLines() > 0
    prompt.rules.posted = nil
    prompt.rules.text:SetText(L.ENTRY_RULES)
    prompt.rules:SetAlpha(1)
    prompt:Show()
    prompt:Refresh()
    if prompt.timer then
        prompt.timer:Cancel()
    end
    prompt.timer = C_Timer.NewTimer(PROMPT_SECONDS, function()
        prompt:Hide()
    end)
end

-------------------------------------------------------------------------------
-- LootCount.lua와 잇는 곳
-------------------------------------------------------------------------------
-- StartSession이 던전 입장(enter), 초기화 판(reset), 미리 만든 기록이 던전에 붙을 때(attach) 부른다.
-- 손으로 초기화했을 때는 부르지 않는다.
ns.OnSessionStart = function(old, trigger)
    local db = ns.GetDB()
    local session = db.session
    if not (session and session.map) or ns.GetTestSession() then
        return
    end
    if db.autoOpen ~= false then
        ns.OpenWindow()
    end
    if db.askOnEntry == false then
        return
    end
    local previous
    if trigger ~= "attach" and old and db.history[1] == old
        and time() - (old.lastActive or 0) <= ns.STALE_SECONDS then
        previous = old
    end
    -- 기록 시작 안내(채팅)와 겹치지 않게 조금 뒤에 띄운다.
    C_Timer.After(0.5, function()
        if db.session == session then
            ShowPrompt(session, previous)
        end
    end)
end

ns.AnnounceRules = AnnounceRules
ns.shareMenu = ns.shareMenu or {}
table.insert(ns.shareMenu, { key = "MENU_RULES", func = AnnounceRules })
ns.slash = ns.slash or {}
ns.slash["룰"] = AnnounceRules
ns.slash.rules = AnnounceRules
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 룰", en = "/lootledger rules", key = "HELP_RULES" })

ns.onLoaded = ns.onLoaded or {}
table.insert(ns.onLoaded, function(db)
    if db.autoOpen == nil then
        db.autoOpen = true
    end
    if db.askOnEntry == nil then
        db.askOnEntry = true
    end
    -- 손대지 않은 예전 기본 룰이면 새 기본 룰(5줄)로 바꾼다. 직접 고친 룰은 그대로 둔다.
    local untouched = db.rulesText == nil
    for _, key in ipairs({ "RULES_OLD", "RULES_OLD_FULL", "RULES_OLD_FOUR", "RULES_OLD_FOUR2", "RULES_OLD_FIVE" }) do
        if db.rulesText == L[key] then
            untouched = true
        end
    end
    if untouched then
        db.rulesText = L.RULES_DEFAULT
    end
end)

-- 설정 > 애드온 > Loot Ledger > 입장·룰 공지
ns.onSettings = ns.onSettings or {}
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_ENTRY_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_ENTRY_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_ENTRY_ABOUT)

    local function Check(anchor, label, note, x, y)
        local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, y)
        local text = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        text:SetPoint("LEFT", check, "RIGHT", 4, 0)
        text:SetText(label)
        local small = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        small:SetPoint("TOPLEFT", text, "BOTTOMLEFT", 0, -3)
        small:SetTextColor(0.7, 0.7, 0.7)
        small:SetText(note)
        return check
    end
    local autoOpen = Check(about, L.SETTINGS_AUTO_OPEN, L.SETTINGS_AUTO_OPEN_NOTE, -4, -14)
    autoOpen:SetScript("OnClick", function(self)
        db.autoOpen = self:GetChecked() and true or false
    end)
    local ask = Check(autoOpen, L.SETTINGS_ASK, L.SETTINGS_ASK_NOTE, 0, -14)
    ask:SetScript("OnClick", function(self)
        db.askOnEntry = self:GetChecked() and true or false
    end)

    local rulesHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    rulesHeading:SetPoint("TOPLEFT", ask, "BOTTOMLEFT", 4, -22)
    rulesHeading:SetText(L.SETTINGS_RULES)
    local rulesNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    rulesNote:SetPoint("LEFT", rulesHeading, "RIGHT", 10, 0)
    rulesNote:SetTextColor(0.7, 0.7, 0.7)
    rulesNote:SetText(L.SETTINGS_RULES_NOTE)

    -- 여러 줄 입력칸: 바탕 칸을 누르면 입력란에 커서가 간다.
    local holder = CreateFrame("Frame", nil, page)
    holder:SetPoint("TOPLEFT", rulesHeading, "BOTTOMLEFT", 0, -8)
    holder:SetSize(560, 128)
    ns.Decorate(holder)
    -- 포에버에서는 BugSack처럼 최신 ScrollFrameTemplate을 쓰고, 없는 클라이언트에서만 예전 틀을 쓴다.
    local made, scroll = pcall(CreateFrame, "ScrollFrame", nil, holder, "ScrollFrameTemplate")
    if not made then
        scroll = CreateFrame("ScrollFrame", nil, holder, "UIPanelScrollFrameTemplate")
    end
    scroll:SetPoint("TOPLEFT", holder, "TOPLEFT", 6, -6)
    scroll:SetPoint("BOTTOMRIGHT", holder, "BOTTOMRIGHT", -26, 6)
    rulesBox = CreateFrame("EditBox", nil, scroll)
    rulesBox:SetMultiLine(true)
    rulesBox:EnableMouse(true)
    rulesBox:SetAutoFocus(false)
    rulesBox:SetFontObject(ChatFontNormal)
    rulesBox:SetWidth(520)
    rulesBox:SetMaxLetters(2000)
    rulesBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    rulesBox:SetScript("OnTextChanged", function(self, userInput)
        if userInput then
            db.rulesText = self:GetText()
        end
    end)
    scroll:SetScrollChild(rulesBox)
    holder:EnableMouse(true)
    holder:SetScript("OnMouseDown", function()
        rulesBox:SetFocus()
    end)

    local post = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    post:SetSize(120, 24)
    post:SetPoint("TOPLEFT", holder, "BOTTOMLEFT", 0, -10)
    post:SetText(L.SETTINGS_RULES_POST)
    post:SetScript("OnClick", function()
        rulesBox:ClearFocus()
        AnnounceRules()
    end)
    local restore = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    restore:SetSize(120, 24)
    restore:SetPoint("LEFT", post, "RIGHT", 8, 0)
    restore:SetText(L.SETTINGS_RULES_DEFAULT)
    restore:SetScript("OnClick", function()
        db.rulesText = L.RULES_DEFAULT
        rulesBox:SetText(db.rulesText)
    end)

    local function Sync()
        autoOpen:SetChecked(db.autoOpen ~= false)
        ask:SetChecked(db.askOnEntry ~= false)
        if not rulesBox:HasFocus() then
            rulesBox:SetText(db.rulesText or "")
        end
    end
    Sync()
    page:SetScript("OnShow", Sync)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_ENTRY_NAME)
end)
