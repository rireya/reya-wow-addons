-- 채팅에서 레벨을 이미 아는 사람의 메시지 앞에 레벨을 붙인다.
-- 게임은 채팅을 보낸 사람의 레벨을 알려 주지 않아서, 파티·공격대원, 길드원, 친구, /누구 결과,
-- 대상·마우스오버·이름표로 본 플레이어의 레벨을 모아 두고 그 사람만 표시한다.
-- 엘스미어 채팅은 블리자드 채팅 처리 결과를 자기 창에 옮겨 그리고, 다른 애드온의 메시지 필터를
-- 그대로 통과시킨다(엘스미어의 링크 표시도 같은 필터를 쓴다). 그래서 메시지 필터만 쓰고 블리자드
-- 함수는 바꾸지 않는다. 던전·공격대 등에서 메시지나 이름이 숨김 값이면 건드리지 않는다.
local ADDON_NAME = ...

local LEVEL_FORMAT = "|cff9d9d9d(%d)|r "
-- 이만큼 다시 보지 못한 사람의 레벨은 저장 파일에서 지운다.
local FORGET_SECONDS = 14 * 24 * 60 * 60
-- 보낸 사람이 곧 말한 사람인 채팅만 고른다. 내가 보낸 귓속말(INFORM)은 받는 사람 이름이 오고,
-- 감정 표현은 이름이 문장 안에 들어가서 뺀다.
local EVENTS = {
    "CHAT_MSG_SAY", "CHAT_MSG_YELL", "CHAT_MSG_WHISPER",
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
    "CHAT_MSG_GUILD", "CHAT_MSG_OFFICER", "CHAT_MSG_CHANNEL",
}

local GROUP_UNITS = {}
for index = 1, 4 do
    table.insert(GROUP_UNITS, "party" .. index)
end
for index = 1, 40 do
    table.insert(GROUP_UNITS, "raid" .. index)
end

local AddFilter = ChatFrameUtil and ChatFrameUtil.AddMessageEventFilter or ChatFrame_AddMessageEventFilter

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    PREFIX = "|cff33ff99[ChatLevel]|r ",
    TITLE = "ChatLevel",
    ON = "on",
    OFF = "off",
    SHOW_STATE = "Levels in chat: %s",
    STATUS = "Levels in chat: %s, known levels: %d",
    TOGGLE_HINT = "Type /chatlevel to turn it on or off.",
    ABOUT = "Adds a level like %s before chat messages from people whose level is known.\n"
        .. "Levels come from party, guild, friends, /who, target, mouseover and nameplates.\n"
        .. "Forgets the level of anyone not seen again for %d days.",
    ENABLE = "Show levels in chat",
    KNOWN_NOW = "Known levels right now: %d",
    COMMANDS = "Commands",
    COMMAND_HELP = "Turn on or off\nShow status and number of known levels",
}
local KO = {
    -- PREFIX와 TITLE은 두 언어 모두 EN 값을 쓴다.
    ON = "켬",
    OFF = "끔",
    SHOW_STATE = "채팅 레벨 표시: %s",
    STATUS = "채팅 레벨 표시: %s, 레벨을 아는 사람: %d명",
    TOGGLE_HINT = "/chatlevel 로 켜고 끕니다.",
    ABOUT = "채팅에서 레벨을 이미 아는 사람의 메시지 앞에 %s 처럼 레벨을 붙입니다.\n"
        .. "레벨은 파티·길드·친구·/누구 목록과 대상·마우스·이름표에서 알게 됩니다.\n"
        .. "%d일 동안 다시 보지 못한 사람의 레벨은 잊습니다.",
    ENABLE = "채팅에 레벨 표시",
    KNOWN_NOW = "지금 레벨을 아는 사람: %d명",
    COMMANDS = "명령어",
    COMMAND_HELP = "켜기·끄기\n상태와 레벨을 아는 사람 수 보기",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

-- 이름(같은 서버면 이름만, 다른 서버면 "이름-서버") -> { level, seen }
local known = {}
local playerName

local function Say(message)
    print(L.PREFIX .. message)
end

-- 포에버의 이름은 "이름 성"이다. 채팅의 보낸 사람과 길드 목록은 "이름 성"(띄어쓰기)으로 오고,
-- UnitName은 성을 두 번째 값(원래 서버 자리)에 준다. 어디서 읽었든 같은 사람이 같은 이름이 되도록,
-- 띄어쓰기 없이 "이름-성"으로 온 이름은 "이름 성"으로 바꾼다. 2026-11-22 전에는 파티·대상·이름표에서
-- 읽은 레벨이 "이름-성"으로 따로 저장되어 채팅에 쓰이지 않았고, 채팅에는 예전 길드 목록 등에서 읽은
-- 레벨이 남았다(다시 파티해도 이전 레벨이 보였다).
local function Key(name)
    if issecretvalue(name) or type(name) ~= "string" or name == "" then
        return nil
    end
    name = Ambiguate(name, "none")
    if not name:find(" ", 1, true) then
        name = name:gsub("%-", " ", 1)
    end
    return name
end

local function Remember(name, level)
    if issecretvalue(level) or type(level) ~= "number" or level <= 0 then
        return
    end
    local key = Key(name)
    if not key then
        return
    end
    local entry = known[key]
    if entry then
        entry.level, entry.seen = level, time()
    else
        known[key] = { level = level, seen = time() }
    end
end

-- 유닛의 "이름 성". UnitName의 두 번째 값이 성이다(위 Key 설명).
local function NameOfUnit(unit)
    local name, surname = UnitName(unit)
    if issecretvalue(name) or issecretvalue(surname) or not name then
        return nil
    end
    if surname and surname ~= "" then
        name = name .. " " .. surname
    end
    return name
end

local function RememberUnit(unit)
    if not UnitExists(unit) then
        return
    end
    local isPlayer = UnitIsPlayer(unit)
    if issecretvalue(isPlayer) or not isPlayer then
        return
    end
    Remember(NameOfUnit(unit), UnitLevel(unit))
end

local function ScanGroup()
    for _, unit in ipairs(GROUP_UNITS) do
        RememberUnit(unit)
    end
end

local function ScanGuild()
    if not IsInGuild() then
        return
    end
    for index = 1, GetNumGuildMembers() do
        local name, _, _, level = GetGuildRosterInfo(index)
        Remember(name, level)
    end
end

local function ScanFriends()
    for index = 1, C_FriendList.GetNumFriends() do
        local info = C_FriendList.GetFriendInfoByIndex(index)
        if info then
            Remember(info.name, info.level)
        end
    end
end

local function ScanWho()
    for index = 1, C_FriendList.GetNumWhoResults() do
        local info = C_FriendList.GetWhoInfo(index)
        if info then
            Remember(info.fullName, info.level)
        end
    end
end

local function Forget()
    local cutoff = time() - FORGET_SECONDS
    for name, entry in pairs(known) do
        if type(entry) ~= "table" or (entry.seen or 0) < cutoff then
            known[name] = nil
        end
    end
end

-- 2026-11-22 전에 "이름-성"으로 저장한 이름을 한 번만 "이름 성"으로 옮긴다. 같은 사람이 두 이름으로
-- 있으면 더 늦게 본 쪽의 레벨을 남긴다. 표를 도는 중에는 새 키를 넣지 않도록 옮길 이름을 먼저 모은다.
local function MigrateNames()
    if ChatLevelDB.nameFormat == 2 then
        return
    end
    local moved = {}
    for name in pairs(known) do
        local key = Key(name)
        if key and key ~= name then
            table.insert(moved, name)
        end
    end
    for _, name in ipairs(moved) do
        local entry, key = known[name], Key(name)
        known[name] = nil
        local other = known[key]
        if type(entry) == "table" and (type(other) ~= "table" or (entry.seen or 0) > (other.seen or 0)) then
            known[key] = entry
        end
    end
    ChatLevelDB.nameFormat = 2
end

-- 바꾼 메시지를 돌려주면 블리자드가 그 글로 줄을 만들고, 엘스미어는 그 줄을 옮겨 그린다.
local function AddLevel(_, _, message, author, ...)
    if not ChatLevelDB.enabled or issecretvalue(message) or type(message) ~= "string" then
        return false
    end
    local key = Key(author)
    if not key or key == playerName then
        return false
    end
    local entry = known[key]
    if not entry then
        return false
    end
    return false, string.format(LEVEL_FORMAT, entry.level) .. message, author, ...
end

local function CountKnown()
    local count = 0
    for _ in pairs(known) do
        count = count + 1
    end
    return count
end

SLASH_CHATLEVEL1 = "/chatlevel"
SlashCmdList.CHATLEVEL = function(message)
    local command = strtrim(message or ""):lower()
    if command == "" then
        ChatLevelDB.enabled = not ChatLevelDB.enabled
        Say(L.SHOW_STATE:format(ChatLevelDB.enabled and L.ON or L.OFF))
    else
        Say(L.STATUS:format(ChatLevelDB.enabled and L.ON or L.OFF, CountKnown()))
        Say(L.TOGGLE_HINT)
    end
end

-------------------------------------------------------------------------------
-- 설정 > 애드온 > 채팅 레벨 (ChatLevel): 켜고 끄기, 레벨을 아는 사람 수, 명령어.
-- 화면은 만들 때 다 채운다(설정 창이 처음 보일 때 OnShow만으로는 비어 보인다는
-- ForeverDungeonJournal의 메모를 따랐다).
-------------------------------------------------------------------------------
local SETTINGS_NAME = L.TITLE

local function CreateSettingsPage()
    local canvas = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
    if not canvas and not InterfaceOptions_AddCategory then
        return
    end
    local page = CreateFrame("Frame")
    page.name = SETTINGS_NAME

    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(SETTINGS_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.ABOUT:format(strtrim(LEVEL_FORMAT:format(60)), math.floor(FORGET_SECONDS / 86400)))

    local enabled = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    enabled:SetSize(26, 26)
    enabled:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -16)
    enabled:SetScript("OnClick", function(self)
        ChatLevelDB.enabled = self:GetChecked() and true or false
    end)
    local enabledLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    enabledLabel:SetPoint("LEFT", enabled, "RIGHT", 2, 0)
    enabledLabel:SetText(L.ENABLE)
    local count = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    count:SetPoint("TOPLEFT", enabled, "BOTTOMLEFT", 4, -10)
    count:SetTextColor(0.7, 0.7, 0.7)

    -- 명령어: 왼쪽 칸(명령)과 오른쪽 칸(설명)을 같은 줄 간격으로 맞춘다.
    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    heading:SetPoint("TOPLEFT", count, "BOTTOMLEFT", 0, -20)
    heading:SetText(L.COMMANDS)
    local left = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    left:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    left:SetJustifyH("LEFT")
    left:SetSpacing(4)
    left:SetText("/chatlevel\n/chatlevel status")
    local right = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    right:SetPoint("TOPLEFT", left, "TOPLEFT", 150, 0)
    right:SetJustifyH("LEFT")
    right:SetSpacing(4)
    right:SetText(L.COMMAND_HELP)

    local function Sync()
        enabled:SetChecked(ChatLevelDB.enabled == true)
        count:SetText(L.KNOWN_NOW:format(CountKnown()))
    end
    Sync()
    page:SetScript("OnShow", Sync)
    if canvas then
        Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(page, SETTINGS_NAME))
    else
        InterfaceOptions_AddCategory(page)
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("UNIT_LEVEL")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("GUILD_ROSTER_UPDATE")
events:RegisterEvent("FRIENDLIST_UPDATE")
events:RegisterEvent("WHO_LIST_UPDATE")
events:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg == ADDON_NAME then
            ChatLevelDB = ChatLevelDB or {}
            if ChatLevelDB.enabled == nil then
                ChatLevelDB.enabled = true
            end
            ChatLevelDB.known = ChatLevelDB.known or {}
            known = ChatLevelDB.known
            MigrateNames()
            Forget()
            CreateSettingsPage()
            for _, chatEvent in ipairs(EVENTS) do
                AddFilter(chatEvent, AddLevel)
            end
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif event == "PLAYER_LOGIN" then
        playerName = Key(NameOfUnit("player"))    -- 채팅의 내 이름("이름 성")과 같게
        ScanGroup()
        if IsInGuild() then
            C_GuildInfo.GuildRoster()
        end
        C_FriendList.ShowFriends()
    elseif event == "GROUP_ROSTER_UPDATE" then
        ScanGroup()
    elseif event == "UNIT_LEVEL" or event == "NAME_PLATE_UNIT_ADDED" then
        RememberUnit(arg)
    elseif event == "PLAYER_TARGET_CHANGED" then
        RememberUnit("target")
    elseif event == "UPDATE_MOUSEOVER_UNIT" then
        RememberUnit("mouseover")
    elseif event == "GUILD_ROSTER_UPDATE" then
        ScanGuild()
    elseif event == "FRIENDLIST_UPDATE" then
        ScanFriends()
    elseif event == "WHO_LIST_UPDATE" then
        ScanWho()
    end
end)
