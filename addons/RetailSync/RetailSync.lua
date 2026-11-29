-- 리테일 기본 설정을 WoW 포에버에 한 번만 적용한다.
-- 계정·캐릭터 CVar와 단축키는 서버에 동기화되어 로컬 파일을 고쳐도 서버 값이
-- 우선할 수 있으므로, 클라이언트가 직접 저장하도록 게임 API로 설정한다.
-- 소리·그래픽과 계정 설정은 계정당 한 번, 캐릭터 설정은 캐릭터마다 한 번 적용한다.
local ADDON_NAME, ns = ...

local CHAT_TIMESTAMP_FORMAT = "%H:%M "
local DEFAULT_BINDING_SET = 0
-- 다른 애드온이 로그인 때 CVar를 맞춘 뒤에 적용해야 값이 유지된다.
local APPLY_DELAY_SECONDS = 3
-- EllesmereUI 채팅은 로그인 2초 뒤에도 CVar를 다시 쓰므로 그 뒤에 확인한다.
local VERIFY_DELAY_SECONDS = 5
-- 포에버가 리테일의 파티클 밀도 5단계를 받지 않아 한 단계 낮춰 적용한다.
local FOREVER_PARTICLE_DENSITY = "4"
-- Platynator 기본 "이름만" 스타일은 길드 이름을 표시해서, 길드 줄을 뺀 사본을 아군에게 쓴다.
local BUILT_IN_FRIENDLY_STYLE = "_name-only"
local FRIENDLY_STYLE_NAME = "아군 이름"
-- 지금보다 줄이되, 전역 비율까지 곱한 크기가 이 배율을 넘지 않게 한다.
local FRIENDLY_NAME_SCALE = 0.8
-- 리테일 ElvUI 배치를 EllesmereUI 좌표(화면 중앙 기준)로 옮긴 값이다. 같은 단축키를 쓰는
-- 바끼리 짝지었고, 버튼 크기(41픽셀)와 간격은 리테일 스크린샷에서 쟀다.
local BAR_BUTTON_SIZE = 30.75
local BAR_LAYOUT = {
    MainBar = { x = 0, y = -508.875, rows = 1 },
    Bar3 = { x = 0, y = -477.375, rows = 1 },
    Bar4 = { x = -252, y = -477.375, rows = 3 },
    Bar5 = { x = 252, y = -477.375, rows = 3 },
    Bar2 = { x = 477, y = -477.375, rows = 4 },
}
local BAR_SETTING_FIELDS = {
    "buttonWidth", "buttonHeight", "overrideNumRows", "orientation",
    "barVisibility", "mouseoverEnabled", "mouseoverAlpha", "_savedBarAlpha",
}
-- 리테일 CooldownManagerCentered와 Sensei 자원 바 배치를 EllesmereUI CDM 값으로 옮긴 값이다.
-- 아이콘 크기(58, 47픽셀)는 Edit Mode 값과 리테일 스크린샷에서 쟀다. 버프 아이콘은 리테일
-- 크기(63픽셀)가 크다는 의견이 있어 포에버에서 쓰던 크기로 둔다.
local COOLDOWN_BARS = {
    cooldowns = {
        iconSize = 43.5, numRows = 2, customTopRowEnabled = true, topRowCount = 6,
        showKeybind = true, keybindAlign = "right", keybindSize = 12,
    },
    utility = { iconSize = 35.25, showKeybind = true, keybindAlign = "right" },
    buffs = { iconSize = 30 },
}
local COOLDOWN_POSITIONS = {
    cooldowns = { x = 0, y = -157.875 },
    utility = { x = 0, y = -261 },
}
-- false는 앵커를 없애고 위 좌표에 둔다는 뜻이다. 자원 바를 아이콘 아래로 옮기면 유틸리티
-- 바의 앵커 자리와 겹치기 때문이다.
local COOLDOWN_ANCHORS = {
    ERB_Power = { target = "CDM_cooldowns", side = "BOTTOM", offsetX = 0, offsetY = 0 },
    ERB_ClassResource = { target = "ERB_Power", side = "BOTTOM", offsetX = 0, offsetY = 0 },
    CDM_buffs = { target = "CDM_cooldowns", side = "TOP", offsetX = 0, offsetY = 0 },
    CDM_utility = false,
}
-- 데미지 글자 크기. 한글 클라이언트에서는 ElvUI도 Expressway를 못 쓰고 기본 한글 폰트를 써서
-- 폰트는 리테일과 같다. Expressway에는 한글이 없으므로 폰트는 두고 크기만 줄인다.
local DAMAGE_TEXT_SCALE = "0.7"
-- 리테일 파티 프레임(블리자드 프레임과 raidFrames* CVar)을 엘스미어 값으로 옮긴 값이다.
-- 체력 수치와 자원 바는 공격대 프레임과 공유하는 값이라 공격대에도 적용된다.
local PARTY_SETTINGS = {
    partyHideSelf = false,
    partyFrameWidth = 141.75,
    partyFrameHeight = 70.5,
    healthTextMode = "percent",
    powerShowForHealer = true,
}
-- 리테일 공격대 프레임(Edit Mode 칸 110×72, 파티마다 세로 5칸, 파티는 오른쪽으로 늘어놓기)을
-- 엘스미어 값으로 옮긴 값이다. 칸 크기는 파티 프레임처럼 리테일 화면 픽셀(약 144×94)에 맞췄다.
local RAID_SETTINGS = {
    frameWidth = 108,
    frameHeight = 70.5,
    unitGrowth = "DOWN",
    groupGrowth = "RIGHT",
}
-- 커진 블록이 대상의 대상 프레임(오른쪽 끝이 화면 중앙 기준 459)을 덮지 않도록 왼쪽 끝을 그
-- 오른쪽에 둔다. 위쪽 끝은 지금 자리 그대로 둔다.
local RAID_LEFT = 461
local RAID_ELEMENT = "RF_RaidFrames"
-- 엘스미어 Tactyks 프로필에는 보호 성기사(1번)와 수호 드루이드(2번) 전용 배치가 따로 있다. 포에버는
-- 직업마다 특성이 하나라서 성기사는 1번, 드루이드는 2번, 전사는 기본 배치를 쓴다. 성기사 캐릭터에서 맞춘
-- 1번 배치를 기본 배치로 삼고 전용 배치를 지워 모든 캐릭터가 한 배치를 쓰게 한다. 특성별 자원 바
-- 값은 배치가 아니라서 그대로 둔다.
local SHARED_LAYOUT_SOURCE = 1
-- 위협 수준 측정기의 기본 자리는 파티·대상 프레임을 가려서 파티 프레임 오른쪽에 둔다.
-- 오른쪽 끝은 퀘스트 추적기가 길어지면 닿는다. 높이는 머리글과 6줄(파티원 5명과 어그로
-- 기준선)이 들어가는 크기다.
local THREAT_METER_KEY = "EUI_ThreatMeter"
local THREAT_METER_LAYOUT = { point = "CENTER", relPoint = "CENTER", x = 625, y = -110, width = 220, height = 140 }
-- 엘스미어 자동 공격 타이머(자원 바, 포에버 전용)를 켜서 플레이어 시전 바 바로 아래에 붙인다.
-- 공격 상태 "전체"는 자동 공격 중이면 청록, 켜 두고 스윙을 기다리면 보라로 칠한다. 탱커에게는
-- 원거리 줄이 필요 없어서 끈다. 기본 자리(가운데 아래 130)는 센터바와 겹쳐서 쓰지 않는다.
local SWING_TIMER_KEY = "ERB_SwingTimer"
local SWING_TIMER_SETTINGS = { enabled = true, attackState = "full", width = 200, showR = false }
local SWING_TIMER_ANCHOR = { target = "ERB_CastBar", side = "BOTTOM", offsetX = 0, offsetY = -3 }
-- 파티 프레임에만 모든 역할의 자원 막대와 자원 퍼센트를 켜고 공격대 프레임은 그대로 둔다.
-- 자원 종류는 막대 색으로 구분하고, 글자는 흰색으로 둔다. 자원 색 글자는 마나 파랑이 어두워
-- 잘 보이지 않았다.
-- 적 이름표(Platynator Tactyks 스타일) 체력 막대 오른쪽 위에 Platynator의 "위협 비율" 글자를 넣는다.
-- 내가 몹을 잡고 있으면 2등과의 차이(+%)를, 아니면 내 위협 %를 보여 준다. 파티나 인스턴스에서만
-- 보이고, 색은 막대의 위협 색을 그대로 쓴다. 숨김 값도 Platynator가 엔진 함수로 글자를 만든다.
local NAMEPLATE_THREAT_STYLE = "Tactyks"
local NAMEPLATE_THREAT_ANCHOR = { "BOTTOMRIGHT", 61, 6 }
local PARTY_MANA_SECTIONS = { "powerBar", "textDisplay" }
local PARTY_MANA_TEXT_COLOR = "custom"
local PARTY_MANA_SETTINGS = {
    party_powerShowForHealer = true,
    party_powerShowForTank = true,
    party_powerShowForDPS = true,
    party_powerTextMode = "percent",
    party_powerTextColorMode = PARTY_MANA_TEXT_COLOR,
    party_powerTextSize = 10,
}

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    PREFIX = "|cff33ff99[RetailSync]|r ",

    PARTY_NOT_FOUND = "Party frame settings not found; not applied.",
    PARTY_POSITIONS_NOT_FOUND = "Party/target frame settings not found; positions not restored.",
    RAID_NOT_FOUND = "Raid frame settings not found; not applied.",
    SWING_NOT_FOUND = "Swing timer settings not found; not enabled.",
    PARTY_MANA_NOT_FOUND = "Party frame settings not found; mana display not enabled.",
    THREAT_METER_NOT_FOUND = "Threat meter not found; not enabled.",
    THREAT_METER_ON = "Threat meter enabled. Type /euitm test for a 10-second preview.",

    REPORT_MACHINE = "sound/graphics settings (%d)",
    REPORT_PARTICLES = "particle density",
    REPORT_ACCOUNT = "account settings (%d)",
    REPORT_BINDINGS = "key bindings (%d)",
    REPORT_CHARACTER = "character settings (%d)",
    REPORT_FRIENDLY = "friendly names",
    REPORT_BARS = "action bar layout",
    REPORT_CDM = "cooldown bar layout",
    REPORT_BUFF_ICONS = "buff icon size",
    REPORT_DAMAGE = "damage text",
    REPORT_PARTY_POSITIONS = "party/target frame positions restored",
    REPORT_MANA_COLOR = "party mana text colour (white)",
    REPORT_DONE = "Done: %s. Type /reload to apply.",
    REPORT_DAMAGE_FONT = "Damage text font returns only after you relog via character select.",
    REPORT_OVERRIDDEN = "Settings reverted by another addon: %s",

    -- Used both in the report list and in undo messages.
    PARTY_FRAMES = "party frames",
    RAID_FRAMES = "raid frames",
    SHARED_LAYOUT = "shared layout for all characters",
    SWING_TIMER = "swing timer",
    PARTY_MANA = "party mana",
    NAMEPLATE_THREAT = "nameplate threat",

    UNDO_IN_COMBAT = "Can't undo during combat.",
    UNDO_DONE = "Undone. Type /reload to apply.",
    UNDO_ITEM_DONE = "Undone: %s. Type /reload to apply.",
    UNDO_BARS = "action bars",
    UNDO_CDM = "cooldown bars",
    UNDO_DAMAGE = "damage text size",
    UNDO_THREAT_METER = "threat meter",

    STATUS_ACCOUNT = "Account: %s",
    STATUS_CHARACTER = "This character: %s",
    NOT_APPLIED = "not applied",
    STATUS_UNDO_HINT = "Type /retailsync undo to revert everything except sound/graphics.",
}
local KO = {
    -- PREFIX is left out on purpose: the chat prefix stays English (EN.PREFIX).
    PARTY_NOT_FOUND = "파티 프레임 설정을 찾지 못해 적용하지 못했습니다.",
    PARTY_POSITIONS_NOT_FOUND = "파티·대상 프레임 설정을 찾지 못해 위치를 되돌리지 못했습니다.",
    RAID_NOT_FOUND = "공격대 프레임 설정을 찾지 못해 적용하지 못했습니다.",
    SWING_NOT_FOUND = "자동 공격 타이머 설정을 찾지 못해 켜지 못했습니다.",
    PARTY_MANA_NOT_FOUND = "파티 프레임 설정을 찾지 못해 마나 표시를 켜지 못했습니다.",
    THREAT_METER_NOT_FOUND = "위협 수준 측정기를 찾지 못해 켜지 못했습니다.",
    THREAT_METER_ON = "위협 수준 측정기를 켰습니다. /euitm test 로 10초 동안 미리 볼 수 있습니다.",

    REPORT_MACHINE = "소리·그래픽 설정 %d개",
    REPORT_PARTICLES = "파티클 밀도",
    REPORT_ACCOUNT = "계정 설정 %d개",
    REPORT_BINDINGS = "단축키 %d개",
    REPORT_CHARACTER = "캐릭터 설정 %d개",
    REPORT_FRIENDLY = "아군 이름 표시",
    REPORT_BARS = "단축바 배치",
    REPORT_CDM = "센터바 배치",
    REPORT_BUFF_ICONS = "버프 아이콘 크기",
    REPORT_DAMAGE = "데미지 글자",
    REPORT_PARTY_POSITIONS = "파티·대상 프레임 위치 복원",
    REPORT_MANA_COLOR = "파티 마나 글자 흰색",
    REPORT_DONE = "적용 완료: %s. /reload 를 입력해 주세요.",
    REPORT_DAMAGE_FONT = "데미지 글자의 한글은 캐릭터 선택 화면으로 나갔다가 다시 접속해야 돌아옵니다.",
    REPORT_OVERRIDDEN = "다른 애드온이 되돌린 설정: %s",

    PARTY_FRAMES = "파티 프레임",
    RAID_FRAMES = "공격대 프레임",
    SHARED_LAYOUT = "모든 캐릭터 같은 배치",
    SWING_TIMER = "자동 공격 타이머",
    PARTY_MANA = "파티 프레임 마나 표시",
    NAMEPLATE_THREAT = "적 이름표 위협 수치",

    UNDO_IN_COMBAT = "전투 중에는 되돌릴 수 없습니다.",
    UNDO_DONE = "되돌렸습니다. /reload 를 입력해 주세요.",
    UNDO_ITEM_DONE = "되돌렸습니다: %s. /reload 를 입력해 주세요.",
    UNDO_BARS = "단축바",
    UNDO_CDM = "센터바",
    UNDO_DAMAGE = "데미지 글자 크기",
    UNDO_THREAT_METER = "위협 수준 측정기",

    STATUS_ACCOUNT = "계정: %s",
    STATUS_CHARACTER = "이 캐릭터: %s",
    NOT_APPLIED = "미적용",
    STATUS_UNDO_HINT = "/retailsync undo 로 소리·그래픽을 뺀 나머지 값을 되돌립니다.",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

local frame = CreateFrame("Frame")

local function Say(message)
    print(L.PREFIX .. message)
end

local function SameValue(a, b)
    if a == b then
        return true
    end
    local numberA, numberB = tonumber(a), tonumber(b)
    return numberA ~= nil and numberA == numberB
end

local function CountKeys(map)
    local count = 0
    for _ in pairs(map) do
        count = count + 1
    end
    return count
end

local function NewLog()
    return {
        time = time(),
        applied = {},
        before = {},
        failed = {},
        missing = {},
        overridden = {},
        unchanged = 0,
    }
end

local function ApplyCVars(list, log)
    for _, entry in ipairs(list) do
        local name, value = entry[1], entry[2]
        local current = C_CVar.GetCVarInfo(name)
        if current == nil then
            table.insert(log.missing, name)
        elseif SameValue(current, value) then
            log.unchanged = log.unchanged + 1
        else
            log.before[name] = current
            local called = pcall(C_CVar.SetCVar, name, value)
            if called and SameValue(C_CVar.GetCVar(name), value) then
                log.applied[name] = value
            else
                log.failed[name] = value
            end
        end
    end
end

local function VerifyCVars(log)
    for name, value in pairs(log.applied) do
        local current = C_CVar.GetCVar(name)
        if not SameValue(current, value) then
            log.overridden[name] = current
        end
    end
end

-- EllesmereUI 채팅은 자기 설정값으로 showTimestamps CVar를 덮어쓰므로 그쪽도 바꾼다.
local function ApplyChatTimestamp(log)
    local db = _G._ECHAT_DB
    local chat = db and db.profile and db.profile.chat
    if chat then
        log.chatTimestampBefore = chat.timestampFormat
        log.chatTimestampChanged = true
        chat.timestampFormat = CHAT_TIMESTAMP_FORMAT
    end
end

local function KnownBindingCommands()
    local known = {}
    for index = 1, GetNumBindings() do
        local command = GetBinding(index)
        if command then
            known[command] = true
        end
    end
    return known
end

local function ApplyBindings()
    local log = { applied = 0, failed = {}, missing = {}, modifiedClicksBefore = {} }
    local known = KnownBindingCommands()
    for _, entry in ipairs(ns.BINDINGS) do
        local key, command = entry[1], entry[2]
        if command and not known[command] then
            table.insert(log.missing, key .. " = " .. command)
        elseif SetBinding(key, command) then
            log.applied = log.applied + 1
        else
            table.insert(log.failed, key)
        end
    end
    for _, entry in ipairs(ns.MODIFIED_CLICKS) do
        local action, modifier = entry[1], entry[2]
        log.modifiedClicksBefore[action] = GetModifiedClick(action)
        SetModifiedClick(action, modifier)
    end
    log.bindingSet = GetCurrentBindingSet()
    SaveBindings(log.bindingSet)
    return log
end

local function ApplyAccount()
    local log = NewLog()
    ApplyCVars(ns.ACCOUNT_CVARS, log)
    ApplyChatTimestamp(log)
    log.bindings = ApplyBindings()
    RetailSyncDB.account = log
    return log
end

local function ApplyCharacter()
    local log = NewLog()
    ApplyCVars(ns.CHARACTER_CVARS, log)
    RetailSyncCharDB.character = log
    return log
end

-- Config.wtf는 실행 중인 클라이언트가 자기 값으로 다시 쓰므로 파일을 고치지 않고,
-- 클라이언트가 직접 저장하도록 게임 API로 설정한다.
local function ApplyMachine()
    local log = NewLog()
    local foreverOnly = {}
    for _, name in ipairs(ns.FOREVER_ONLY_CVARS) do
        table.insert(foreverOnly, { name, C_CVar.GetCVar(name) })
    end
    ApplyCVars(ns.MACHINE_CVARS, log)
    local defaults = {}
    for _, name in ipairs(ns.MACHINE_DEFAULT_CVARS) do
        table.insert(defaults, { name, C_CVar.GetCVarDefault(name) })
    end
    ApplyCVars(defaults, log)
    ApplyCVars(foreverOnly, log)
    RetailSyncDB.machine = log
    return log
end

local function ApplyParticleDensity()
    local log = NewLog()
    -- 단계를 바꾸면 세부 값이 따라 바뀔 수 있어, 리테일과 맞춘 세부 값을 다시 넣는다.
    local density = C_CVar.GetCVar("particleDensity")
    ApplyCVars({
        { "graphicsParticleDensity", FOREVER_PARTICLE_DENSITY },
        { "particleDensity", density },
    }, log)
    RetailSyncDB.particleDensity = log
    return log
end

local function GetPlatynatorShowOptions()
    local config = _G.PLATYNATOR_CONFIG
    local profile = config and config.Profiles and config.Profiles[_G.PLATYNATOR_CURRENT_PROFILE]
    return profile and profile.show_nameplates
end

-- Platynator는 접속 때 자기 프로필 값으로 아군 이름표 CVar를 덮어쓰므로 프로필도 바꾼다.
local function ApplyFriendlyNames()
    local show = GetPlatynatorShowOptions()
    if not show then
        return nil
    end
    local log = NewLog()
    log.friendlyPlayerBefore = show.friendlyPlayer
    show.friendlyPlayer = true
    ApplyCVars(ns.FRIENDLY_NAME_CVARS, log)
    RetailSyncCharDB.friendlyNames = log
    return log
end

-- 저장된 스타일은 Platynator가 로드할 때 최신 형식으로 올려 준다. 올리기 전의 스타일이
-- 이름표에 쓰이지 않도록, 저장 직전인 로그아웃 때 넣는다.
local function ApplyFriendlyStyle()
    local config = _G.PLATYNATOR_CONFIG
    if not (config and config.Profiles) then
        return
    end
    local log = { time = time(), scaleBefore = {} }
    for profileName, profile in pairs(config.Profiles) do
        for _, assignment in ipairs(profile.design_assignments or {}) do
            if assignment.style == BUILT_IN_FRIENDLY_STYLE and profile.designs then
                log.scaleBefore[profileName] = assignment.scale
                assignment.style = FRIENDLY_STYLE_NAME
                assignment.scale = math.min(assignment.scale * FRIENDLY_NAME_SCALE,
                    FRIENDLY_NAME_SCALE / (profile.global_scale or 1))
                profile.designs[FRIENDLY_STYLE_NAME] = C_EncodingUtil.DeserializeJSON(ns.FRIENDLY_STYLE_JSON)
            end
        end
    end
    RetailSyncDB.friendlyStyle = log
end

local function RestoreFriendlyStyle(log)
    for profileName, profile in pairs(_G.PLATYNATOR_CONFIG.Profiles) do
        for _, assignment in ipairs(profile.design_assignments or {}) do
            if assignment.style == FRIENDLY_STYLE_NAME then
                assignment.style = BUILT_IN_FRIENDLY_STYLE
                assignment.scale = log.scaleBefore[profileName]
            end
        end
    end
end

-- 모듈의 db.profile은 EllesmereUIDB의 프로필 표 자체다. 유닛 프레임처럼 애드온 객체에 db를
-- 두지 않는 모듈이 있어서 저장 위치에서 바로 찾는다.
local function GetAddonProfile(addonName)
    local db = _G.EllesmereUIDB
    local profile = db and db.profiles and db.profiles[db.activeProfile]
    return profile and profile.addons and profile.addons[addonName]
end

-- 스펙별 레이아웃이 적용되면 그쪽 값이 현재 값을 덮어쓰므로 모두 함께 바꾼다.
local function GetLayerTables(field, live)
    local tables = { live = live }
    local db = _G.EllesmereUIDB
    local profile = db and db.profiles and db.profiles[db.activeProfile]
    local overrides = profile and profile.specUnlockOverrides
    if overrides then
        tables.baseline = overrides.baselineLayout and overrides.baselineLayout[field]
        for id, layout in pairs(overrides.layouts or {}) do
            tables["layout" .. id] = layout[field]
        end
    end
    return tables, profile
end

local function ApplyBarLayout()
    local barProfile = GetAddonProfile("EllesmereUIActionBars")
    if not barProfile then
        return nil
    end
    local log = NewLog()
    log.settings = {}
    log.positions = {}
    local positionTables = GetLayerTables("abPos", barProfile.barPositions)
    for name, positions in pairs(positionTables) do
        log.positions[name] = CopyTable(positions)
    end
    for key, layout in pairs(BAR_LAYOUT) do
        local settings = barProfile.bars[key]
        log.settings[key] = {}
        for _, field in ipairs(BAR_SETTING_FIELDS) do
            log.settings[key][field] = settings[field]
        end
        settings.buttonWidth = BAR_BUTTON_SIZE
        settings.buttonHeight = BAR_BUTTON_SIZE
        settings.overrideNumRows = layout.rows
        settings.orientation = nil
        settings.barVisibility = "always"
        settings.mouseoverEnabled = false
        settings.mouseoverAlpha = 1
        settings._savedBarAlpha = nil
        for _, positions in pairs(positionTables) do
            positions[key] = { point = "CENTER", relPoint = "CENTER", x = layout.x, y = layout.y }
        end
    end
    RetailSyncDB.barLayout = log
    return log
end

local function RestoreBarLayout(log)
    local barProfile = GetAddonProfile("EllesmereUIActionBars")
    if not barProfile then
        return
    end
    for key, saved in pairs(log.settings) do
        local settings = barProfile.bars[key]
        for _, field in ipairs(BAR_SETTING_FIELDS) do
            settings[field] = saved[field]
        end
    end
    local positionTables = GetLayerTables("abPos", barProfile.barPositions)
    for name, saved in pairs(log.positions) do
        local positions = positionTables[name]
        if positions then
            for key in pairs(BAR_LAYOUT) do
                positions[key] = saved[key]
            end
        end
    end
end

local function GetAnchorTables()
    local db = _G.EllesmereUIDB
    local tables, profile = GetLayerTables("anchors", db and db.unlockAnchors)
    tables.saved = profile and profile.unlockLayout and profile.unlockLayout.anchors
    return tables
end

local function FindCooldownBar(cooldownProfile, key)
    for _, bar in ipairs(cooldownProfile.cdmBars.bars) do
        if bar.key == key then
            return bar
        end
    end
end

local function ApplyCooldownLayout()
    local cooldownProfile = GetAddonProfile("EllesmereUICooldownManager")
    if not cooldownProfile then
        return nil
    end
    local log = NewLog()
    log.settings = {}
    log.positions = {}
    log.anchors = {}
    for key, values in pairs(COOLDOWN_BARS) do
        local bar = FindCooldownBar(cooldownProfile, key)
        if bar then
            log.settings[key] = {}
            for field, value in pairs(values) do
                log.settings[key][field] = bar[field]
                bar[field] = value
            end
        end
    end
    for name, positions in pairs(GetLayerTables("cdmPos", cooldownProfile.cdmBarPositions)) do
        log.positions[name] = {}
        for key, position in pairs(COOLDOWN_POSITIONS) do
            log.positions[name][key] = positions[key]
            positions[key] = { point = "CENTER", relPoint = "CENTER", x = position.x, y = position.y }
        end
    end
    for name, anchors in pairs(GetAnchorTables()) do
        log.anchors[name] = {}
        for key, anchor in pairs(COOLDOWN_ANCHORS) do
            log.anchors[name][key] = anchors[key]
            anchors[key] = anchor and CopyTable(anchor) or nil
        end
    end
    RetailSyncDB.cooldownLayout = log
    return log
end

-- 센터바 배치가 리테일 크기로 먼저 적용된 계정도 버프 아이콘 크기를 한 번 맞춘다.
local function ApplyBuffIconSize()
    local cooldownProfile = GetAddonProfile("EllesmereUICooldownManager")
    local bar = cooldownProfile and FindCooldownBar(cooldownProfile, "buffs")
    if not bar then
        return nil
    end
    local log = NewLog()
    log.iconSizeBefore = bar.iconSize
    bar.iconSize = COOLDOWN_BARS.buffs.iconSize
    RetailSyncDB.buffIconSize = log
    return log
end

-- 먼저 지정했던 Expressway를 지워 게임 기본 폰트로 돌린다. 폰트는 접속할 때 읽으므로
-- 재접속해야 돌아오고, 크기는 바로 바뀐다.
local function ApplyDamageText()
    local db = _G.EllesmereUIDB
    if not db then
        return nil
    end
    local log = NewLog()
    db.fctFont = nil
    db.fctFontPath = nil
    db.fctFontPathFor = nil
    ApplyCVars({ { "WorldTextScale_v2", DAMAGE_TEXT_SCALE } }, log)
    RetailSyncDB.damageText = log
    return log
end

local function ApplyPartyLayout()
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        Say(L.PARTY_NOT_FOUND)
        return nil
    end
    local log = NewLog()
    log.settings = {}
    for field, value in pairs(PARTY_SETTINGS) do
        log.settings[field] = raidProfile[field]
        raidProfile[field] = value
    end
    RetailSyncDB.partyLayout = log
    return log
end

local function RestorePartyLayout(log)
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        return
    end
    for field in pairs(PARTY_SETTINGS) do
        raidProfile[field] = log.settings[field]
    end
end

-- 파티·대상 프레임은 원래 자리에 두기로 해서, 먼저 옮긴 기록이 남아 있으면 되돌린다.
local function RestorePartyPositions()
    local log = RetailSyncDB.partyLayout
    if not (log and log.targetPosition) then
        return nil
    end
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    local unitProfile = GetAddonProfile("EllesmereUIUnitFrames")
    if not (raidProfile and unitProfile) then
        Say(L.PARTY_POSITIONS_NOT_FOUND)
        return nil
    end
    raidProfile.partyUnlockPos = log.partyPosition
    unitProfile.positions.target.x = log.targetPosition.x
    unitProfile.positions.target.y = log.targetPosition.y
    local elementTables = GetLayerTables("elems")
    for name, saved in pairs(log.elements) do
        local elements = elementTables[name]
        if elements then
            for key, position in pairs(saved) do
                elements[key].x, elements[key].y = position.x, position.y
            end
        end
    end
    log.partyPosition, log.targetPosition, log.elements = nil, nil, nil
    return NewLog()
end

-- 공격대 블록의 자리 계산은 엘스미어 자신의 함수로 한다. 저장 위치는 20인 블록의 가운데라서
-- 칸 크기가 바뀌면 왼쪽 위 모서리를 다시 계산해야 한다.
local function GetRaidModule()
    local modules = _G.EllesmereUI and _G.EllesmereUI._ModuleNS
    local module = modules and modules.EllesmereUIRaidFrames
    if module and module._RFBaseTopLeft and module._RFFootprint and module._RFEffectiveGrowth
        and module.RF_CellSpacing and module.RF_GroupSpacing then
        return module
    end
end

local function ApplyRaidLayout()
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    local module = GetRaidModule()
    if not (raidProfile and module) then
        Say(L.RAID_NOT_FOUND)
        return nil
    end
    -- 크기를 바꾸기 전의 왼쪽 위 모서리(UIParent 왼쪽 아래 기준)다. 저장 위치가 없으면 nil이다.
    local left, top = module._RFBaseTopLeft()
    local log = NewLog()
    log.settings = {}
    for field, value in pairs(RAID_SETTINGS) do
        log.settings[field] = raidProfile[field]
        raidProfile[field] = value
    end
    log.position = raidProfile.unlockPos and CopyTable(raidProfile.unlockPos)
    log.elements = {}
    if left then
        local unitGrowth, groupGrowth = module._RFEffectiveGrowth(
            raidProfile.unitGrowth, raidProfile.groupGrowth, raidProfile.mergeGroups)
        local width, height = module._RFFootprint(raidProfile.frameWidth, raidProfile.frameHeight,
            unitGrowth, groupGrowth, module.RF_CellSpacing(raidProfile), module.RF_GroupSpacing(raidProfile))
        local halfWidth, halfHeight = UIParent:GetWidth() / 2, UIParent:GetHeight() / 2
        local x = math.max(left, halfWidth + RAID_LEFT) + width / 2 - halfWidth
        local y = top - height / 2 - halfHeight
        raidProfile.unlockPos = { point = "CENTER", relPoint = "CENTER", x = x, y = y }
        for name, elements in pairs(GetLayerTables("elems")) do
            local element = elements[RAID_ELEMENT]
            if element then
                log.elements[name] = CopyTable(element)
                element.point, element.relPoint = "CENTER", "CENTER"
                element.x, element.y, element.w, element.h = x, y, width, height
            end
        end
    end
    RetailSyncDB.raidLayout = log
    return log
end

local function RestoreRaidLayout(log)
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        return
    end
    for field in pairs(RAID_SETTINGS) do
        raidProfile[field] = log.settings[field]
    end
    local elementTables = GetLayerTables("elems")
    -- 모든 캐릭터가 1번(성기사) 배치를 함께 쓰는 중이면 그 배치에 있던 원래 자리로 되돌린다.
    local sharedLog = RetailSyncDB.sharedLayout
    local sharedOld = sharedLog and not sharedLog.undone and log.elements["layout" .. SHARED_LAYOUT_SOURCE]
    if sharedOld then
        raidProfile.unlockPos = { point = sharedOld.point, relPoint = sharedOld.relPoint, x = sharedOld.x, y = sharedOld.y }
        if elementTables.baseline then
            elementTables.baseline[RAID_ELEMENT] = CopyTable(sharedOld)
        end
        return
    end
    if log.position then
        raidProfile.unlockPos = log.position
    end
    for name, saved in pairs(log.elements) do
        local elements = elementTables[name]
        if elements then
            elements[RAID_ELEMENT] = saved
        end
    end
end

local function GetUnlockStore()
    local db = _G.EllesmereUIDB
    local profile = db and db.profiles and db.profiles[db.activeProfile]
    return profile and profile.specUnlockOverrides
end

-- 공격대 단계가 다른 배치를 쓰는 캐릭터에서 먼저 돌면 그 캐릭터의 공격대 자리를
-- 기준으로 계산된다. 공유 배치에는 1번 배치에 있던 원래 자리에서 다시 계산한 값을 넣는다.
local function SetSharedRaidElement(shared)
    local raidLog = RetailSyncDB.raidLayout
    local old = raidLog and raidLog.elements and raidLog.elements["layout" .. SHARED_LAYOUT_SOURCE]
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    local module = GetRaidModule()
    if not (old and old.point == "CENTER" and old.relPoint == "CENTER" and old.w and old.h
        and raidProfile and module) then
        return
    end
    local unitGrowth, groupGrowth = module._RFEffectiveGrowth(
        raidProfile.unitGrowth, raidProfile.groupGrowth, raidProfile.mergeGroups)
    local width, height = module._RFFootprint(raidProfile.frameWidth, raidProfile.frameHeight,
        unitGrowth, groupGrowth, module.RF_CellSpacing(raidProfile), module.RF_GroupSpacing(raidProfile))
    local x = math.max(old.x - old.w / 2, RAID_LEFT) + width / 2
    local y = old.y + old.h / 2 - height / 2
    shared.elems[RAID_ELEMENT] = { point = "CENTER", relPoint = "CENTER", x = x, y = y, w = width, h = height }
    raidProfile.unlockPos = { point = "CENTER", relPoint = "CENTER", x = x, y = y }
end

local function ApplySharedLayout()
    local store = GetUnlockStore()
    local ellesmere = _G.EllesmereUI
    if not (store and store.layouts and store.layouts[SHARED_LAYOUT_SOURCE] and ellesmere
        and ellesmere.SpecOverrides_RemoveUnlockLayout and ellesmere.SpecOverrides_ApplyUnlock) then
        return nil
    end
    -- 이번 접속에서 옮긴 자리를 먼저 지금 배치에 담는다. 1번 배치를 쓰는 성기사라면 1번 배치가 최신이 된다.
    if ellesmere.SpecOverrides_HarvestUnlockLayout then
        ellesmere.SpecOverrides_HarvestUnlockLayout()
    end
    local log = NewLog()
    log.baselineLayout = store.baselineLayout and CopyTable(store.baselineLayout)
    log.layouts = CopyTable(store.layouts)
    local shared = CopyTable(store.layouts[SHARED_LAYOUT_SOURCE])
    shared.elems = shared.elems or {}
    SetSharedRaidElement(shared)
    store.baselineLayout = shared
    local ids = {}
    for id in pairs(store.layouts) do
        table.insert(ids, id)
    end
    -- 지우는 배치가 지금 화면의 배치면 엘스미어가 기본 배치를 화면에 다시 그린다.
    for _, id in ipairs(ids) do
        ellesmere.SpecOverrides_RemoveUnlockLayout(id)
    end
    ellesmere.SpecOverrides_ApplyUnlock(nil, true)
    RetailSyncDB.sharedLayout = log
    return log
end

local function RestoreSharedLayout(log)
    local store = GetUnlockStore()
    local ellesmere = _G.EllesmereUI
    if not (store and ellesmere and ellesmere.SpecOverrides_ApplyUnlock) then
        return
    end
    store.baselineLayout = log.baselineLayout
    store.layouts = CopyTable(log.layouts)
    store.active = nil
    ellesmere.SpecOverrides_ApplyUnlock(nil, true)
    log.undone = true
end

-- 앵커는 지금 값과 모든 배치에 함께 넣는다. 원래 앵커가 없던 곳은 false로 적어 두고 되돌릴 때 지운다.
local function ApplySwingTimer()
    local barProfile = GetAddonProfile("EllesmereUIResourceBars")
    local settings = barProfile and barProfile.swingTimer
    if not settings then
        Say(L.SWING_NOT_FOUND)
        return nil
    end
    local log = NewLog()
    log.settings = {}
    for field, value in pairs(SWING_TIMER_SETTINGS) do
        log.settings[field] = settings[field]
        settings[field] = value
    end
    log.anchors = {}
    for name, anchors in pairs(GetAnchorTables()) do
        log.anchors[name] = anchors[SWING_TIMER_KEY] and CopyTable(anchors[SWING_TIMER_KEY]) or false
        anchors[SWING_TIMER_KEY] = CopyTable(SWING_TIMER_ANCHOR)
    end
    RetailSyncDB.swingTimer = log
    return log
end

local function RestoreSwingTimer(log)
    local barProfile = GetAddonProfile("EllesmereUIResourceBars")
    local settings = barProfile and barProfile.swingTimer
    if settings then
        for field in pairs(SWING_TIMER_SETTINGS) do
            settings[field] = log.settings[field]
        end
    end
    local anchorTables = GetAnchorTables()
    for name, saved in pairs(log.anchors) do
        local anchors = anchorTables[name]
        if anchors then
            anchors[SWING_TIMER_KEY] = saved or nil
        end
    end
end

-- 파티 프레임은 구역마다 공격대 설정을 따를지 정할 수 있다. 따르지 않는 구역은 party_ 값을 먼저
-- 읽고, 없는 값은 공격대 값으로 채운다.
local function ApplyPartyMana()
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        Say(L.PARTY_MANA_NOT_FOUND)
        return nil
    end
    local log = NewLog()
    log.sections = {}
    log.settings = {}
    raidProfile.partySyncSections = raidProfile.partySyncSections or {}
    for _, section in ipairs(PARTY_MANA_SECTIONS) do
        log.sections[section] = raidProfile.partySyncSections[section]
        raidProfile.partySyncSections[section] = false
    end
    for field, value in pairs(PARTY_MANA_SETTINGS) do
        log.settings[field] = raidProfile[field]
        raidProfile[field] = value
    end
    RetailSyncDB.partyMana = log
    return log
end

local function RestorePartyMana(log)
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        return
    end
    local sections = raidProfile.partySyncSections
    if sections then
        for _, section in ipairs(PARTY_MANA_SECTIONS) do
            sections[section] = log.sections[section]
        end
    end
    for field in pairs(PARTY_MANA_SETTINGS) do
        raidProfile[field] = log.settings[field]
    end
end

-- 자원 색 글자로 먼저 적용한 계정도 글자를 흰색으로 한 번 바꾼다.
local function ApplyPartyManaColor()
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if not raidProfile then
        return nil
    end
    local log = NewLog()
    log.colorModeBefore = raidProfile.party_powerTextColorMode
    raidProfile.party_powerTextColorMode = PARTY_MANA_TEXT_COLOR
    RetailSyncDB.partyManaColor = log
    return log
end

local function RestorePartyManaColor(log)
    local raidProfile = GetAddonProfile("EllesmereUIRaidFrames")
    if raidProfile then
        raidProfile.party_powerTextColorMode = log.colorModeBefore
    end
end

local function FindThreatText(design)
    for index, text in ipairs(design.texts or {}) do
        if text.kind == "threat" then
            return index
        end
    end
end

-- 막대의 위협 색 설정(안전·주의·경고·다른 탱커)을 글자에도 쓴다.
local function CopyBarThreatColors(design)
    for _, bar in ipairs(design.bars or {}) do
        for _, autoColor in ipairs(bar.autoColors or {}) do
            if autoColor.kind == "threat" then
                return CopyTable(autoColor)
            end
        end
    end
end

-- 위젯 값은 Platynator 디자이너가 "위협 비율"을 넣을 때 쓰는 기본값과 같은 형식이다.
-- 스타일은 이미 최신 형식이라 로드할 때 바뀌지 않는다.
local function ApplyNameplateThreat()
    local config = _G.PLATYNATOR_CONFIG
    if not (config and config.Profiles) then
        return nil
    end
    local log = NewLog()
    log.profiles = {}
    for profileName, profile in pairs(config.Profiles) do
        local design = profile.designs and profile.designs[NAMEPLATE_THREAT_STYLE]
        if design and design.texts and not FindThreatText(design) then
            table.insert(design.texts, {
                kind = "threat",
                scale = 0.71,
                layer = 2,
                anchor = CopyTable(NAMEPLATE_THREAT_ANCHOR),
                color = { r = 1, g = 1, b = 1 },
                maxWidth = 0,
                align = "RIGHT",
                shorten = "NONE",
                showPercentSymbol = true,
                value = "raw",
                autoColors = { CopyBarThreatColors(design) },
                showWhenGrouped = true,
            })
            log.profiles[profileName] = true
        end
    end
    if not next(log.profiles) then
        return nil
    end
    RetailSyncDB.nameplateThreat = log
    return log
end

local function RestoreNameplateThreat(log)
    local config = _G.PLATYNATOR_CONFIG
    if not (config and config.Profiles) then
        return
    end
    for profileName in pairs(log.profiles) do
        local profile = config.Profiles[profileName]
        local design = profile and profile.designs and profile.designs[NAMEPLATE_THREAT_STYLE]
        local index = design and FindThreatText(design)
        if index then
            table.remove(design.texts, index)
        end
    end
end

local function RestoreCooldownLayout(log)
    local cooldownProfile = GetAddonProfile("EllesmereUICooldownManager")
    if not cooldownProfile then
        return
    end
    for key, saved in pairs(log.settings) do
        local bar = FindCooldownBar(cooldownProfile, key)
        if bar then
            for field in pairs(COOLDOWN_BARS[key]) do
                bar[field] = saved[field]
            end
        end
    end
    local positionTables = GetLayerTables("cdmPos", cooldownProfile.cdmBarPositions)
    for name, saved in pairs(log.positions) do
        local positions = positionTables[name]
        if positions then
            for key in pairs(COOLDOWN_POSITIONS) do
                positions[key] = saved[key]
            end
        end
    end
    local anchorTables = GetAnchorTables()
    for name, saved in pairs(log.anchors) do
        local anchors = anchorTables[name]
        if anchors then
            for key in pairs(COOLDOWN_ANCHORS) do
                anchors[key] = saved[key]
            end
        end
    end
end

local function GetThreatMeter()
    return _G.EllesmereUI and _G.EllesmereUI._ThreatMeter
end

-- 켜는 값은 측정기 자체 함수로 바로 반영되어 재접속이 필요 없다. 스펙별 레이아웃에도 기본
-- 자리가 저장돼 있어 함께 바꾸고, 이미 옮긴 측정기는 그 자리에 둔다.
local function ApplyThreatMeter()
    local meter = GetThreatMeter()
    if not meter then
        Say(L.THREAT_METER_NOT_FOUND)
        return
    end
    local settings = meter.Cfg()
    local layout = THREAT_METER_LAYOUT
    local log = NewLog()
    log.settings = {
        enabled = settings.enabled,
        position = settings.position,
        width = settings.width,
        height = settings.height,
    }
    log.elements = {}
    if not settings.position then
        settings.position = { point = layout.point, relPoint = layout.relPoint, x = layout.x, y = layout.y }
        settings.width, settings.height = layout.width, layout.height
        for name, elements in pairs(GetLayerTables("elems")) do
            local element = elements[THREAT_METER_KEY]
            if element then
                log.elements[name] = CopyTable(element)
                element.point, element.relPoint = layout.point, layout.relPoint
                element.x, element.y = layout.x, layout.y
                element.w, element.h = layout.width, layout.height
            end
        end
    end
    settings.enabled = true
    meter.Apply()
    RetailSyncDB.threatMeter = log
    Say(L.THREAT_METER_ON)
end

local function RestoreThreatMeter(log)
    local meter = GetThreatMeter()
    if not meter then
        return
    end
    local settings = meter.Cfg()
    settings.enabled, settings.position = log.settings.enabled, log.settings.position
    settings.width, settings.height = log.settings.width, log.settings.height
    local elementTables = GetLayerTables("elems")
    for name, saved in pairs(log.elements) do
        local elements = elementTables[name]
        if elements then
            elements[THREAT_METER_KEY] = saved
        end
    end
    meter.Apply()
end

local function Report(logs)
    local parts = {}
    if logs.machine then
        table.insert(parts, string.format(L.REPORT_MACHINE, CountKeys(logs.machine.applied)))
    end
    if logs.particleDensity then
        table.insert(parts, L.REPORT_PARTICLES)
    end
    if logs.account then
        table.insert(parts, string.format(L.REPORT_ACCOUNT, CountKeys(logs.account.applied)))
        table.insert(parts, string.format(L.REPORT_BINDINGS, logs.account.bindings.applied))
    end
    if logs.character then
        table.insert(parts, string.format(L.REPORT_CHARACTER, CountKeys(logs.character.applied)))
    end
    if logs.friendly then
        table.insert(parts, L.REPORT_FRIENDLY)
    end
    if logs.barLayout then
        table.insert(parts, L.REPORT_BARS)
    end
    if logs.cooldownLayout then
        table.insert(parts, L.REPORT_CDM)
    end
    if logs.buffIconSize then
        table.insert(parts, L.REPORT_BUFF_ICONS)
    end
    if logs.damageText then
        table.insert(parts, L.REPORT_DAMAGE)
    end
    if logs.partyLayout then
        table.insert(parts, L.PARTY_FRAMES)
    end
    if logs.partyPositions then
        table.insert(parts, L.REPORT_PARTY_POSITIONS)
    end
    if logs.raidLayout then
        table.insert(parts, L.RAID_FRAMES)
    end
    if logs.sharedLayout then
        table.insert(parts, L.SHARED_LAYOUT)
    end
    if logs.swingTimer then
        table.insert(parts, L.SWING_TIMER)
    end
    if logs.partyMana then
        table.insert(parts, L.PARTY_MANA)
    end
    if logs.partyManaColor then
        table.insert(parts, L.REPORT_MANA_COLOR)
    end
    if logs.nameplateThreat then
        table.insert(parts, L.NAMEPLATE_THREAT)
    end
    Say(string.format(L.REPORT_DONE, table.concat(parts, ", ")))
    if logs.damageText then
        Say(L.REPORT_DAMAGE_FONT)
    end
    local overridden = {}
    for _, log in pairs(logs) do
        for name in pairs(log.overridden) do
            table.insert(overridden, name)
        end
    end
    if #overridden > 0 then
        Say(string.format(L.REPORT_OVERRIDDEN, table.concat(overridden, ", ")))
    end
end

local function Run()
    if InCombatLockdown() then
        frame:RegisterEvent("PLAYER_REGEN_ENABLED")
        return
    end
    if not RetailSyncDB.threatMeter then
        ApplyThreatMeter()
    end
    local logs = {
        machine = not RetailSyncDB.machine and ApplyMachine() or nil,
        particleDensity = not RetailSyncDB.particleDensity and ApplyParticleDensity() or nil,
        account = not RetailSyncDB.account and ApplyAccount() or nil,
        character = not RetailSyncCharDB.character and ApplyCharacter() or nil,
        friendly = not RetailSyncCharDB.friendlyNames and ApplyFriendlyNames() or nil,
        barLayout = not RetailSyncDB.barLayout and ApplyBarLayout() or nil,
        cooldownLayout = not RetailSyncDB.cooldownLayout and ApplyCooldownLayout() or nil,
        buffIconSize = not RetailSyncDB.buffIconSize and ApplyBuffIconSize() or nil,
        damageText = not RetailSyncDB.damageText and ApplyDamageText() or nil,
        partyLayout = not RetailSyncDB.partyLayout and ApplyPartyLayout() or nil,
        partyPositions = RestorePartyPositions(),
        raidLayout = not RetailSyncDB.raidLayout and ApplyRaidLayout() or nil,
        swingTimer = not RetailSyncDB.swingTimer and ApplySwingTimer() or nil,
        partyMana = not RetailSyncDB.partyMana and ApplyPartyMana() or nil,
        nameplateThreat = not RetailSyncDB.nameplateThreat and ApplyNameplateThreat() or nil,
    }
    -- 파티 마나 단계 뒤에 해야 처음 적용하는 계정에서도 기록이 맞다.
    if not RetailSyncDB.partyManaColor then
        logs.partyManaColor = ApplyPartyManaColor()
    end
    -- 공격대 단계의 기록을 쓰므로 그 뒤에 한다.
    if not RetailSyncDB.sharedLayout then
        logs.sharedLayout = ApplySharedLayout()
    end
    if next(logs) == nil then
        return
    end
    C_Timer.After(VERIFY_DELAY_SECONDS, function()
        for _, log in pairs(logs) do
            VerifyCVars(log)
        end
        Report(logs)
    end)
end

local function RestoreCVars(log)
    for name, value in pairs(log.before) do
        C_CVar.SetCVar(name, value)
    end
    log.undone = true
end

-- 서버에 올라간 값은 파일 백업으로 되돌릴 수 없어서 게임 안에서 되돌린다.
-- 적용 기록은 남겨 두어 다음 접속 때 다시 적용되지 않게 한다.
local function Undo()
    if InCombatLockdown() then
        Say(L.UNDO_IN_COMBAT)
        return
    end
    -- 배치 단계들이 모든 특성 배치에 되돌림 값을 쓰므로 특성 배치를 먼저 되살린다.
    if RetailSyncDB.sharedLayout then
        RestoreSharedLayout(RetailSyncDB.sharedLayout)
    end
    local accountLog, characterLog = RetailSyncDB.account, RetailSyncCharDB.character
    if characterLog then
        RestoreCVars(characterLog)
    end
    local friendlyLog = RetailSyncCharDB.friendlyNames
    if friendlyLog then
        RestoreCVars(friendlyLog)
        local show = GetPlatynatorShowOptions()
        if show then
            show.friendlyPlayer = friendlyLog.friendlyPlayerBefore
        end
    end
    if RetailSyncDB.friendlyStyle and _G.PLATYNATOR_CONFIG then
        RestoreFriendlyStyle(RetailSyncDB.friendlyStyle)
    end
    if RetailSyncDB.barLayout then
        RestoreBarLayout(RetailSyncDB.barLayout)
    end
    if RetailSyncDB.cooldownLayout then
        RestoreCooldownLayout(RetailSyncDB.cooldownLayout)
    end
    if RetailSyncDB.damageText then
        RestoreCVars(RetailSyncDB.damageText)
    end
    if RetailSyncDB.partyLayout then
        RestorePartyLayout(RetailSyncDB.partyLayout)
    end
    if RetailSyncDB.raidLayout then
        RestoreRaidLayout(RetailSyncDB.raidLayout)
    end
    if RetailSyncDB.swingTimer then
        RestoreSwingTimer(RetailSyncDB.swingTimer)
    end
    if RetailSyncDB.partyManaColor then
        RestorePartyManaColor(RetailSyncDB.partyManaColor)
    end
    if RetailSyncDB.nameplateThreat and _G.PLATYNATOR_CONFIG then
        RestoreNameplateThreat(RetailSyncDB.nameplateThreat)
    end
    if RetailSyncDB.partyMana then
        RestorePartyMana(RetailSyncDB.partyMana)
    end
    if RetailSyncDB.threatMeter then
        RestoreThreatMeter(RetailSyncDB.threatMeter)
    end
    if accountLog and not accountLog.undone then
        RestoreCVars(accountLog)
        if accountLog.chatTimestampChanged and _G._ECHAT_DB then
            _G._ECHAT_DB.profile.chat.timestampFormat = accountLog.chatTimestampBefore
        end
        for action, modifier in pairs(accountLog.bindings.modifiedClicksBefore) do
            SetModifiedClick(action, modifier)
        end
        LoadBindings(DEFAULT_BINDING_SET)
        SaveBindings(accountLog.bindings.bindingSet)
    end
    Say(L.UNDO_DONE)
end

local function UndoLayout(log, restore, label)
    if InCombatLockdown() then
        Say(L.UNDO_IN_COMBAT)
    elseif log then
        restore(log)
        Say(string.format(L.UNDO_ITEM_DONE, label))
    end
end

local function ShowStatus()
    local accountLog, characterLog = RetailSyncDB.account, RetailSyncCharDB.character
    Say(string.format(L.STATUS_ACCOUNT, accountLog and date("%Y-%m-%d %H:%M", accountLog.time) or L.NOT_APPLIED))
    Say(string.format(L.STATUS_CHARACTER, characterLog and date("%Y-%m-%d %H:%M", characterLog.time) or L.NOT_APPLIED))
    Say(L.STATUS_UNDO_HINT)
end

SLASH_RETAILSYNC1 = "/retailsync"
SlashCmdList.RETAILSYNC = function(message)
    local command = strtrim(message or ""):lower()
    if command == "undo" then
        Undo()
    elseif command == "undo bars" then
        UndoLayout(RetailSyncDB.barLayout, RestoreBarLayout, L.UNDO_BARS)
    elseif command == "undo cdm" then
        UndoLayout(RetailSyncDB.cooldownLayout, RestoreCooldownLayout, L.UNDO_CDM)
    elseif command == "undo damage" then
        UndoLayout(RetailSyncDB.damageText, RestoreCVars, L.UNDO_DAMAGE)
    elseif command == "undo party" then
        UndoLayout(RetailSyncDB.partyLayout, RestorePartyLayout, L.PARTY_FRAMES)
    elseif command == "undo raid" then
        UndoLayout(RetailSyncDB.raidLayout, RestoreRaidLayout, L.RAID_FRAMES)
    elseif command == "undo layout" then
        UndoLayout(RetailSyncDB.sharedLayout, RestoreSharedLayout, L.SHARED_LAYOUT)
    elseif command == "undo swing" then
        UndoLayout(RetailSyncDB.swingTimer, RestoreSwingTimer, L.SWING_TIMER)
    elseif command == "undo mana" then
        UndoLayout(RetailSyncDB.partyMana, RestorePartyMana, L.PARTY_MANA)
    elseif command == "undo nameplate" then
        UndoLayout(RetailSyncDB.nameplateThreat, RestoreNameplateThreat, L.NAMEPLATE_THREAT)
    elseif command == "undo threat" then
        UndoLayout(RetailSyncDB.threatMeter, RestoreThreatMeter, L.UNDO_THREAT_METER)
    else
        ShowStatus()
    end
end

frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_ENTERING_WORLD")
frame:RegisterEvent("PLAYER_LOGOUT")
frame:SetScript("OnEvent", function(self, event, loadedAddon)
    if event == "ADDON_LOADED" and loadedAddon == ADDON_NAME then
        RetailSyncDB = RetailSyncDB or {}
        RetailSyncCharDB = RetailSyncCharDB or {}
        self:UnregisterEvent("ADDON_LOADED")
    elseif event == "PLAYER_ENTERING_WORLD" then
        self:UnregisterEvent("PLAYER_ENTERING_WORLD")
        C_Timer.After(APPLY_DELAY_SECONDS, Run)
    elseif event == "PLAYER_REGEN_ENABLED" then
        self:UnregisterEvent("PLAYER_REGEN_ENABLED")
        Run()
    elseif event == "PLAYER_LOGOUT" and not RetailSyncDB.friendlyStyle then
        ApplyFriendlyStyle()
    end
end)
