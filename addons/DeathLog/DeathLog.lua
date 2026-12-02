-- Death Log: 죽을 때 근처에 있던 적 플레이어와 마지막에 맞은 공격을 남긴다.
-- 포에버는 전투 기록을 애드온에 주지 않아서 "누가 죽였나"를 바로 읽을 수 없다(docs/forever-api.md). 그래서
--   1) 평소에 이름표, 대상, 마우스오버, 주시로 보인 적 플레이어를 적어 두고(0.5초마다 나를 대상으로 잡았는지도 본다),
--   2) 죽으면 직전 60초 안에 본 적과, 게임 피해 미터의 죽음 기록(C_DamageMeter의 Deaths → C_DeathRecap)에서
--      마지막 공격 몇 개를 함께 저장한다.
-- 2026-11-29 처음 만들 때는 이 값들이 포에버에서 읽히는지 몰라서 DeathLogDB.reads에 센다(/죽음 확인).
-- 0.2.0(2026-11-30)부터 채팅 줄 대신 창(Window.lua)으로 보여 준다. 이 파일은 기록을 맡고, 창은 ns로 부른다.
-- 모의 시험: tests/DeathLog/test_death_log.py (함수 이름과 갈래가 같다).
local ADDON_NAME, ns = ...

local SCAN_SECONDS = 0.5
-- 메모리에 두는 적 기록과, 죽을 때 저장하는 범위(죽기 직전 이만큼 안에 본 적)
local KEEP_SECONDS, WINDOW_SECONDS = 120, 60
local MAX_ENEMIES, MAX_DEATHS, MAX_HITS = 10, 100, 5
-- 죽음 기록은 죽은 뒤 조금 있다가 생기고, 전투가 끝난 뒤에도 잠깐 숨김 값으로 온다(EllesmereUI 피해 미터 메모:
-- 전투 제한이 풀리는 것이 전투 끝보다 늦다). 그래서 죽은 뒤 이 시각(초)마다 다시 본다.
local RECAP_TRIES = { 0.5, 1.5, 3, 6, 12 }
-- 죽음 기록의 마지막 공격 시각으로 지난번 죽음의 기록인지 가린다. 그 시각이 어느 시계인지 몰라서(문서 없음)
-- time()처럼 큰 수면 time()·서버 시각과, GetTime처럼 보이면(죽기 전 한 시간 안) GetTime과 견준다.
-- 그 밖의 시계(예: 세션 안 초)면 견줄 수 없어서 믿는다.
local FRESH_SECONDS, RECENT_SECONDS, EPOCH_SECONDS = 30, 3600, 1000000000
-- 접속이나 /reload 직후 이만큼 안에 오는 PLAYER_DEAD는 이미 죽어 있던 것이라 새로 적지 않는다.
local LOAD_SECONDS = 3
local UNITS = { "target", "mouseover", "focus" }
-- 적을 적지 않는 곳: 파티 던전, 공격대, 시나리오(적 플레이어가 없다)
local QUIET_INSTANCES = { party = true, raid = true, scenario = true }
local SESSION_KINDS = { "Current", "Overall" }

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    PREFIX = "|cffcc3333[Death Log]|r ",
    TITLE = "Death Log",
    -- 창 (Window.lua)
    COUNT = "%d/%d",
    LIST_EMPTY = "No deaths recorded yet.",
    HITS_HEAD = "Last hits",
    COL_AMOUNT = "Amount",
    COL_AGO = "Before",
    AGO = "%.1fs",
    AGO_LONG = "%ds",
    READING = "Reading the death recap…",
    HITS_NONE = "No death recap (%s)",
    MELEE = "Melee",
    HEAL = "Heal",
    UNKNOWN_SPELL = "Unknown attack",
    OVERKILL = "overkill %s",
    ENEMIES_HEAD = "Nearby enemies: %d",
    NO_ENEMY = "No enemy players seen nearby",
    KILLER = "killer",
    ON_ME = "on you",
    SEEN_AGO = "%ds ago",
    TIP_LEVEL = "level %s",
    DETAIL_SEEN = "seen %ds before",
    DETAIL_ON_ME = "targeting you %ds before",
    DETAIL_TARGETED = "you targeted them",
    TIP_KILLER = "Same as the attacker in the death recap",
    TIP_PICK = { "Pick another death", "Click for the list of recent deaths.",
        "Scroll on the window to step through them." },
    KEEPS = "Keeps your last %d deaths.",
    MENU_TITLE = "Recent deaths",
    CLOSE = { "Close", "Esc closes it too." },
    LIST_ENEMIES = "%d enemies",
    LIST_ON_ME = "%s on you",
    LIST_NO_ENEMY = "no enemies seen",
    -- 채팅 (명령어와 /deathlog check)
    NO_SUCH = "There is no death #%d (recorded: %d).",
    CHECK_HEAD = "What was read (DeathLogDB.reads):",
    CHECK_DEATHS = "Deaths %d · death recap found %d, not found %d · damage meter: %s",
    CHECK_UNITS = "Player check read %d, hidden %d · attackable check read %d, hidden %d",
    CHECK_NAMES = "Enemy names read %d, hidden %d · guild read %d, hidden %d · targeting you read %d, hidden %d",
    CHECK_GUID = "Enemy GUID read %d, hidden %d",
    CHECK_WHY = "Why a recap was not kept: %s",
    CHECK_FIELDS = "Recap fields: %s",
    CHECK_SOURCE = "Attacker name field: %s",
    CHECK_ERRORS = "Errors by place: %s",
    CHECK_ERROR = "First error: %s",
    NO_WINDOW = "Could not open the window. See the error lines in /deathlog check or BugSack.",
    NONE_YET = "none yet",
    YES = "yes",
    NO = "no",
    UNKNOWN = "unknown",
    HELP = "/deathlog · /deathlog <number> · /deathlog check",
    -- 설정
    ABOUT = "Remembers nearby enemy players and the last hits when you die.\n"
        .. "Opens a window when players were involved.",
    NOTIFY = "Open the window when you die",
    NOTIFY_NOTE = "Only when enemy players were nearby or a player killed you.",
    COMMANDS_HEADING = "Commands",
    COMMAND_LIST = "/deathlog\n/deathlog <number>\n/deathlog check",
    COMMAND_HELP = "Open or close the window\nShow that death in the window\nWhat could be read (in chat)",
}
local KO = {
    -- PREFIX, TITLE, COUNT는 두 언어 모두 EN 값을 쓴다.
    LIST_EMPTY = "아직 기록한 죽음이 없습니다.",
    HITS_HEAD = "마지막 공격",
    COL_AMOUNT = "피해",
    COL_AGO = "죽기 전",
    AGO = "%.1f초",
    AGO_LONG = "%d초",
    READING = "죽음 기록을 읽는 중…",
    HITS_NONE = "죽음 기록을 못 읽었습니다 (%s)",
    MELEE = "근접 공격",
    HEAL = "치유",
    UNKNOWN_SPELL = "알 수 없는 공격",
    OVERKILL = "넘침 %s",
    ENEMIES_HEAD = "근처 적 %d명",
    NO_ENEMY = "근처에서 본 적 플레이어 없음",
    KILLER = "죽임",
    ON_ME = "나를 노림",
    SEEN_AGO = "%d초 전",
    TIP_LEVEL = "레벨 %s",
    DETAIL_SEEN = "%d초 전에 봄",
    DETAIL_ON_ME = "%d초 전에 나를 노림",
    DETAIL_TARGETED = "내가 대상으로 잡음",
    TIP_KILLER = "죽음 기록의 때린 사람과 같음",
    TIP_PICK = { "다른 죽음 고르기", "누르면 최근 죽음 목록이 뜹니다.", "창 위에서 휠을 굴리면 앞뒤로 넘깁니다." },
    KEEPS = "죽음은 최근 %d번까지 남습니다.",
    MENU_TITLE = "최근 죽음",
    CLOSE = { "닫기", "Esc로도 닫힙니다." },
    LIST_ENEMIES = "적 %d명",
    LIST_ON_ME = "%s 나를 노림",
    LIST_NO_ENEMY = "근처 적 없음",
    NO_SUCH = "%d번째 기록이 없습니다 (기록 %d개).",
    CHECK_HEAD = "읽힌 것 (DeathLogDB.reads):",
    CHECK_DEATHS = "죽음 %d번 · 죽음 기록 찾음 %d번, 못 찾음 %d번 · 피해 미터: %s",
    CHECK_UNITS = "플레이어 판별 읽음 %d, 숨김 %d · 공격 가능 판별 읽음 %d, 숨김 %d",
    CHECK_NAMES = "적 이름 읽음 %d, 숨김 %d · 길드 읽음 %d, 숨김 %d · 나를 노림 읽음 %d, 숨김 %d",
    CHECK_GUID = "적 GUID 읽음 %d, 숨김 %d",
    CHECK_WHY = "죽음 기록을 못 붙인 까닭: %s",
    CHECK_FIELDS = "죽음 기록의 칸: %s",
    CHECK_SOURCE = "때린 사람 이름 칸: %s",
    CHECK_ERRORS = "오류 난 곳: %s",
    CHECK_ERROR = "처음 난 오류: %s",
    NO_WINDOW = "창을 열지 못했습니다. /죽음 확인의 오류 줄이나 BugSack을 봐 주세요.",
    NONE_YET = "아직 없음",
    YES = "있음",
    NO = "없음",
    UNKNOWN = "모름",
    HELP = "/죽음 · /죽음 번호 · /죽음 확인",
    ABOUT = "죽었을 때 근처에 있던 적 플레이어와 마지막에 맞은 공격을 기록합니다.\n"
        .. "플레이어와 얽힌 죽음이면 창으로 보여 줍니다.",
    NOTIFY = "죽으면 창 띄우기",
    NOTIFY_NOTE = "근처에 적 플레이어가 있었거나 플레이어에게 죽었을 때만 뜹니다.",
    COMMANDS_HEADING = "명령어",
    COMMAND_LIST = "/죽음\n/죽음 번호\n/죽음 확인",
    COMMAND_HELP = "창 열기와 닫기\n그 기록을 창에서 보기\n무엇이 읽혔는지 채팅에 보기",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

local enemies = {}   -- [이름 성] = 적 기록 (시각은 GetTime 기준)
local plates = {}    -- [nameplateN] = true: 지금 보이는 이름표
local watching = false
local enteredAt = 0  -- 마지막 PLAYER_ENTERING_WORLD 시각 (GetTime)

local function Say(message)
    print(L.PREFIX .. message)
end

-- 접속이나 /reload로 재시도 타이머가 사라진 죽음(recap이 없음)은 다시 읽을 수 없어서 lost로 둔다.
-- 그러지 않으면 창에 "읽는 중…"이 남는다. 불러올 때는 읽는 중인 죽음이 있을 수 없다.
local function ForgetPending(deaths)
    for _, death in ipairs(deaths) do
        if death.recap == nil then
            death.recap = "lost"
        end
    end
end

local function InitDB()
    DeathLogDB = DeathLogDB or {}
    DeathLogDB.deaths = DeathLogDB.deaths or {}
    DeathLogDB.reads = DeathLogDB.reads or {}
    ForgetPending(DeathLogDB.deaths)
    -- notify: 죽으면 창 띄우기(0.1.0에서는 채팅 알림이었다. 같은 키를 쓴다)
    if DeathLogDB.notify == nil then
        DeathLogDB.notify = true
    end
end

-- 포에버에서 값이 읽히는지 저장 파일과 /죽음 확인으로 볼 수 있게 센다.
local function CountRead(name, value)
    local state = issecretvalue(value) and "secret" or value == nil and "empty" or "plain"
    local key = (IsInInstance() and "instance." or "world.") .. name .. "." .. state
    DeathLogDB.reads[key] = (DeathLogDB.reads[key] or 0) + 1
end

local function ReadCount(name, state)
    local reads = DeathLogDB.reads
    return (reads["world." .. name .. "." .. state] or 0) + (reads["instance." .. name .. "." .. state] or 0)
end

-- 숨김 값이면 nil을 돌려준다. 읽힌 횟수를 센다.
local function Plain(value, name)
    CountRead(name, value)
    if issecretvalue(value) then
        return nil
    end
    return value
end

local function Text(value)
    if issecretvalue(value) or type(value) ~= "string" then
        return nil
    end
    return value
end

-- 빈 글도 없는 것으로 본다(죽음 기록의 근접 공격은 spellName이 ""이다: EllesmereUI도 그렇게 본다).
local function Word(value)
    local text = Text(value)
    if text == "" then
        return nil
    end
    return text
end

local function PlainWord(value, name)
    return Word(Plain(value, name))
end

-- 처음 써 보는 API가 많아서, 오류는 첫 것만 남기고 넘어간다(BugSack이 오류를 숨긴다). 됐으면 true.
local function Guarded(where, fn, ...)
    local ok, message = pcall(fn, ...)
    if not ok then
        CountRead("error." .. where, true)
        if not DeathLogDB.lastError then
            DeathLogDB.lastError = where .. ": " .. tostring(message)
        end
    end
    return ok
end

local function Commas(number)
    local text = tostring(math.floor(math.abs(number) + 0.5)):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    text = text:gsub("^,", "")
    return (number < 0 and "-" or "") .. text
end

local function FullName(e)
    return e.name .. (e.surname and (" " .. e.surname) or "")
end

-- 적 플레이어(공격할 수 있는 플레이어) 하나를 적는다. how: "plate", "target", "mouseover", "focus"
-- 직업, 종족, 레벨, 길드, GUID는 아직 모르면 볼 때마다 다시 읽는다(길드는 늦게 채워질 수 있다).
local function NoteUnit(unit, how)
    if not UnitExists(unit) then
        return
    end
    local isPlayer = UnitIsPlayer(unit)
    CountRead("isPlayer", isPlayer)
    if issecretvalue(isPlayer) or not isPlayer then
        return
    end
    local canAttack = UnitCanAttack("player", unit)
    CountRead("canAttack", canAttack)
    if issecretvalue(canAttack) or not canAttack then
        return
    end
    -- 포에버 이름은 "이름 성"이고, UnitName은 성을 두 번째 값(서버 자리)으로 돌려준다.
    local name, surname = UnitName(unit)
    name = PlainWord(name, "enemyName")
    if not name then
        return
    end
    surname = Word(surname)
    local now = GetTime()
    local key = FullName({ name = name, surname = surname })
    local e = enemies[key]
    if not e then
        e = { name = name, surname = surname, first = now, seen = 0 }
        enemies[key] = e
    end
    if not e.class then
        local className, classFile = UnitClass(unit)
        e.class, e.classFile = PlainWord(className, "enemyClass"), Word(classFile)
    end
    e.race = e.race or PlainWord(UnitRace(unit), "enemyRace")
    e.level = e.level or Plain(UnitLevel(unit), "enemyLevel")
    e.guild = e.guild or PlainWord(GetGuildInfo(unit), "enemyGuild")
    -- 창에서 죽음 기록의 때린 사람(sourceGUID)과 맞춰 보려고 남긴다.
    e.guid = e.guid or PlainWord(UnitGUID(unit), "enemyGUID")
    e.last, e.seen = now, e.seen + 1
    if how == "target" then
        e.targeted = true
    end
    local onMe = UnitIsUnit(unit .. "target", "player")
    CountRead("targetsMe", onMe)
    if not issecretvalue(onMe) and onMe then
        e.targeting = now
    end
end

local function Scan()
    if not (watching and DeathLogDB) then
        return
    end
    for unit in pairs(plates) do
        Guarded("note", NoteUnit, unit, "plate")
    end
    for _, unit in ipairs(UNITS) do
        Guarded("note", NoteUnit, unit, unit)
    end
    local now = GetTime()
    for key, e in pairs(enemies) do
        if now - e.last > KEEP_SECONDS then
            enemies[key] = nil
        end
    end
end

local function NotePlates()
    if not (C_NamePlate and C_NamePlate.GetNamePlates) then
        return
    end
    local ok, list = pcall(C_NamePlate.GetNamePlates)
    if not ok or issecretvalue(list) or type(list) ~= "table" then
        return
    end
    for _, plate in ipairs(list) do
        local unit = plate.namePlateUnitToken
        if Text(unit) then
            plates[unit] = true
        end
    end
end

local function UpdateWatching()
    local _, instanceType = IsInInstance()
    watching = not QUIET_INSTANCES[Text(instanceType) or "none"]
    if not watching then
        wipe(enemies)
    end
end

local function NoteMeter()
    local available
    if C_DamageMeter and C_DamageMeter.IsDamageMeterAvailable then
        local ok, value = pcall(C_DamageMeter.IsDamageMeterAvailable)
        if ok then
            available = value
        end
    end
    CountRead("meterAvailable", available)
    if not issecretvalue(available) then
        DeathLogDB.meterAvailable = available
    end
end

-- 나를 노린 사람 먼저(최근에 노린 순), 그다음 최근에 본 순, 같으면 이름 순.
local function EnemyOrder(a, b)
    if (a.onMeAgo ~= nil) ~= (b.onMeAgo ~= nil) then
        return a.onMeAgo ~= nil
    end
    if a.onMeAgo and a.onMeAgo ~= b.onMeAgo then
        return a.onMeAgo < b.onMeAgo
    end
    if a.ago ~= b.ago then
        return a.ago < b.ago
    end
    return FullName(a) < FullName(b)
end

-- 죽기 직전 WINDOW_SECONDS 안에 본 적을 MAX_ENEMIES명까지 저장용으로 옮긴다.
-- 나를 노린 것도 WINDOW_SECONDS 안의 일만 센다.
local function SnapshotEnemies(now)
    local list = {}
    for _, e in pairs(enemies) do
        if now - e.last <= WINDOW_SECONDS then
            local onMe = e.targeting and now - e.targeting <= WINDOW_SECONDS and math.floor(now - e.targeting) or nil
            table.insert(list, {
                name = e.name, surname = e.surname, class = e.class, classFile = e.classFile, race = e.race,
                level = e.level, guild = e.guild, guid = e.guid, ago = math.floor(now - e.last), onMeAgo = onMe,
                targeted = e.targeted or nil, seen = e.seen,
            })
        end
    end
    table.sort(list, EnemyOrder)
    for index = #list, MAX_ENEMIES + 1, -1 do
        list[index] = nil
    end
    return list
end

-- 레벨을 모르거나(못 읽음) 해골(10 넘게 높음)이면 ??
local function LevelText(level)
    if type(level) ~= "number" or level <= 0 then
        return "??"
    end
    return tostring(level)
end

local function ClassColored(e, text)
    local color = e.classFile and C_ClassColor and C_ClassColor.GetClassColor(e.classFile)
    return color and color:WrapTextInColorCode(text) or text
end

-- 죽음 기록에는 치유도 들어 온다(EllesmereUI: SPELL_HEAL, SPELL_PERIODIC_HEAL).
local function IsHeal(hit)
    return hit.isHeal == true or (type(hit.event) == "string" and hit.event:find("_HEAL", 1, true) ~= nil)
end

-- 마지막으로 맞은 공격: 새것부터 보아 치유가 아닌 첫 줄
local function KillingHit(death)
    for _, hit in ipairs(death.hits or {}) do
        if not IsHeal(hit) then
            return hit
        end
    end
    return nil
end

-- 공격 이름: 기술 이름이 없으면 기술 번호로 찾고, 그래도 없으면 근접 공격(SWING), 이름 없는 치유, 알 수 없음
local function HitName(hit)
    local name = Word(hit.spellName)
    if not name and type(hit.spellId) == "number" and hit.spellId > 0 and C_Spell and C_Spell.GetSpellName then
        name = Word(C_Spell.GetSpellName(hit.spellId))
    end
    if not name and type(hit.event) == "string" and hit.event:find("SWING", 1, true) then
        name = L.MELEE
    end
    if not name and IsHeal(hit) then
        name = L.HEAL
    end
    return name or L.UNKNOWN_SPELL
end

local function Place(death)
    local zone = death.zone or ""
    if death.subzone and death.subzone ~= zone then
        return zone .. " · " .. death.subzone
    end
    return zone
end

-- 플레이어와 얽힌 죽음인지: 근처에 적 플레이어가 있었거나, 마지막 일격을 한 쪽이 플레이어나 사냥꾼 펫
-- (GUID가 Player-, Pet-). 몹이나 낙사로 죽은 것은 창을 띄우지 않고 기록만 한다.
local function IsPlayerDeath(death)
    if #(death.enemies or {}) > 0 then
        return true
    end
    local hit = KillingHit(death)
    local guid = hit and Word(hit.sourceGUID)
    return guid ~= nil and (guid:find("^Player") ~= nil or guid:find("^Pet") ~= nil)
end

-- 창에 알린다(Window.lua). 창 쪽 오류가 기록을 건드리지 않게 보호 안에서 부른다.
local function Saved(death)
    if ns.OnDeathSaved then
        ns.OnDeathSaved(death)
    end
end

local function Done(death)
    if ns.OnRecapDone then
        ns.OnRecapDone(death)
    end
end

local function LocalRecapID(sources)
    local best
    for _, source in ipairs(sources) do
        local id = source.deathRecapID
        if source.isLocalPlayer and not issecretvalue(id) and type(id) == "number" and id > 0 then
            best = (not best or id > best) and id or best
        end
    end
    return best
end

-- 피해 미터 죽음 기록에서 이번 죽음의 recapID(isLocalPlayer는 숨김 값이 아니다). 가장 큰 것이 새것이다.
-- 지난번에 저장한 것과 같으면 그 세션은 아직 새 기록이 없는 것이라 다음 세션을 본다.
local function PickRecapID(last)
    if not (C_DamageMeter and C_DamageMeter.GetCombatSessionFromType and Enum.DamageMeterType
            and Enum.DamageMeterSessionType) then
        return nil, "noApi"
    end
    local sawSame = false
    for _, kind in ipairs(SESSION_KINDS) do
        local ok, session = pcall(C_DamageMeter.GetCombatSessionFromType, Enum.DamageMeterSessionType[kind],
            Enum.DamageMeterType.Deaths)
        local sources = ok and not issecretvalue(session) and type(session) == "table" and session.combatSources
        local best = not issecretvalue(sources) and type(sources) == "table" and LocalRecapID(sources) or nil
        if best then
            if best ~= last then
                return best
            end
            sawSame = true
        end
    end
    return nil, sawSame and "same" or "noEntry"
end

-- 공격 하나에서 숨김 값이 아닌 글, 숫자, 참거짓 칸만 옮긴다. 칸 이름과 읽힘을 센다(/죽음 확인).
local function CopyHit(event, fields)
    local copy = {}
    for key, value in pairs(event) do
        local name = tostring(key)
        CountRead("recap." .. name, value)
        fields[name] = issecretvalue(value) and "secret" or type(value)
        if not issecretvalue(value) then
            local kind = type(value)
            if kind == "string" or kind == "number" or kind == "boolean" then
                copy[name] = value
            end
        end
    end
    return copy
end

-- 죽음 기록의 공격(새것부터 MAX_HITS개). 치유도 섞여 온다.
local function ReadHits(recapID)
    if not (C_DeathRecap and C_DeathRecap.GetRecapEvents) then
        return nil, "noApi"
    end
    local ok, events = pcall(C_DeathRecap.GetRecapEvents, recapID)
    if not ok or issecretvalue(events) or type(events) ~= "table" or #events == 0 then
        return nil, "empty"
    end
    local hits, fields = {}, {}
    for index = 1, math.min(#events, MAX_HITS) do
        local event = events[index]
        if not issecretvalue(event) and type(event) == "table" then
            table.insert(hits, CopyHit(event, fields))
        end
    end
    DeathLogDB.recapFields = fields
    return hits
end

-- 칸이 아직 숨김 값이라 아무것도 못 옮겼으면 쓸모가 없다(조금 뒤에 다시 본다).
local function Usable(hits)
    local hit = hits and hits[1]
    return hit ~= nil and (type(hit.amount) == "number" or Word(hit.spellName) ~= nil
        or type(hit.spellId) == "number" or type(hit.timestamp) == "number")
end

-- 마지막 공격 시각이 죽은 때와 맞는지(clock: GetTime, stamp: time(), server: 서버 시각).
local function IsFresh(hits, clock, stamp, server)
    local newest = hits and hits[1] and hits[1].timestamp
    if type(newest) ~= "number" then
        return true
    end
    if newest >= EPOCH_SECONDS then
        return math.abs(newest - stamp) <= FRESH_SECONDS or math.abs(newest - server) <= FRESH_SECONDS
    end
    if newest >= clock - RECENT_SECONDS and newest <= clock + FRESH_SECONDS then
        return clock - newest <= FRESH_SECONDS
    end
    return true
end

local RecapStep

local function ReadRecap(death, clock, try)
    local recapID, why = PickRecapID(DeathLogDB.lastRecap)
    local last = try >= #RECAP_TRIES
    if recapID then
        local hits, reason = ReadHits(recapID)
        local server = GetServerTime and GetServerTime() or death.at
        if hits and hits[1] then
            death.recapStamp = hits[1].timestamp
        end
        if hits and (Usable(hits) or last) and IsFresh(hits, clock, death.at, server) then
            DeathLogDB.lastRecap = recapID
            death.recapID = recapID
            death.hits = hits
            death.recap = Usable(hits) and "ok" or "secret"
            CountRead("recap", "ok")
            Guarded("window", Done, death)
            return
        end
        why = not hits and reason or not Usable(hits) and "secret" or "stale"
    end
    if not last then
        C_Timer.After(RECAP_TRIES[try + 1] - RECAP_TRIES[try], function()
            RecapStep(death, clock, try + 1)
        end)
        return
    end
    death.recap = why
    CountRead("recap", nil)
    CountRead("recapWhy." .. tostring(why), true)
    Guarded("window", Done, death)
end

-- 죽음 기록 읽기가 오류로 끝나도 창에는 알린다.
function RecapStep(death, clock, try)
    if not Guarded("recap", ReadRecap, death, clock, try) then
        death.recap = "error"
        Guarded("window", Done, death)
    end
end

local function NotePlace(death)
    local _, instanceType = IsInInstance()
    death.zone = Word(GetRealZoneText())
    death.subzone = Word(GetSubZoneText())
    death.level = Plain(UnitLevel("player"), "myLevel")
    death.instance = Text(instanceType)
    local mapID = C_Map and C_Map.GetBestMapForUnit and C_Map.GetBestMapForUnit("player")
    if not issecretvalue(mapID) and mapID then
        local position = C_Map.GetPlayerMapPosition(mapID, "player")
        if not issecretvalue(position) and position then
            local x, y = position:GetXY()
            if not (issecretvalue(x) or issecretvalue(y)) then
                death.map, death.x, death.y = mapID, x, y
            end
        end
    end
end

-- 죽음 하나를 먼저 저장해 두고, 장소와 근처 적은 따로 보호 안에서 채운다(하나가 실패해도 기록은 남는다).
local function OnDeath()
    local now = GetTime()
    if now - enteredAt < LOAD_SECONDS then
        CountRead("deathOnLoad", true)
        return
    end
    local death = { at = time(), who = Word(UnitName("player")), enemies = {} }
    table.insert(DeathLogDB.deaths, 1, death)
    for index = #DeathLogDB.deaths, MAX_DEATHS + 1, -1 do
        DeathLogDB.deaths[index] = nil
    end
    CountRead("death", true)
    Guarded("place", NotePlace, death)
    if watching then
        Guarded("enemies", function()
            death.enemies = SnapshotEnemies(now)
        end)
    end
    Guarded("window", Saved, death)
    C_Timer.After(RECAP_TRIES[1], function()
        RecapStep(death, now, 1)
    end)
end

-- 죽음 기록의 칸 가운데 때린 사람 이름일 만한 것(source, caster, attacker가 들어간 이름)
local function SourceFields(fields)
    local names = {}
    for name, kind in pairs(fields) do
        local lower = name:lower()
        if lower:find("source", 1, true) or lower:find("caster", 1, true) or lower:find("attacker", 1, true) then
            table.insert(names, name .. "(" .. kind .. ")")
        end
    end
    table.sort(names)
    return names
end

-- reads의 "<곳>.<kind>.<이름>.plain" 횟수를 이름별로 더한다. kind "recapWhy"면 못 붙인 까닭별("same 1, secret 2"),
-- "error"면 오류 난 곳별("window 3"). 이름 순.
local function CountsBy(reads, kind)
    local counts = {}
    for key, count in pairs(reads) do
        local name = key:match("%." .. kind .. "%.(.+)%.plain$")
        if name then
            counts[name] = (counts[name] or 0) + count
        end
    end
    local parts = {}
    for name, count in pairs(counts) do
        table.insert(parts, name .. " " .. count)
    end
    table.sort(parts)
    return parts
end

local function ShowCheck()
    Say(L.CHECK_HEAD)
    local meter = DeathLogDB.meterAvailable
    print(L.CHECK_DEATHS:format(ReadCount("death", "plain"), ReadCount("recap", "plain"), ReadCount("recap", "empty"),
        meter == nil and L.UNKNOWN or meter and L.YES or L.NO))
    print(L.CHECK_UNITS:format(ReadCount("isPlayer", "plain"), ReadCount("isPlayer", "secret"),
        ReadCount("canAttack", "plain"), ReadCount("canAttack", "secret")))
    print(L.CHECK_NAMES:format(ReadCount("enemyName", "plain"), ReadCount("enemyName", "secret"),
        ReadCount("enemyGuild", "plain"), ReadCount("enemyGuild", "secret"),
        ReadCount("targetsMe", "plain"), ReadCount("targetsMe", "secret")))
    print(L.CHECK_GUID:format(ReadCount("enemyGUID", "plain"), ReadCount("enemyGUID", "secret")))
    local why = CountsBy(DeathLogDB.reads, "recapWhy")
    if #why > 0 then
        print(L.CHECK_WHY:format(table.concat(why, ", ")))
    end
    local fields, all = DeathLogDB.recapFields or {}, {}
    for name, kind in pairs(fields) do
        table.insert(all, name .. "(" .. kind .. ")")
    end
    table.sort(all)
    print(L.CHECK_FIELDS:format(#all > 0 and table.concat(all, ", ") or L.NONE_YET))
    local sources = SourceFields(fields)
    print(L.CHECK_SOURCE:format(#sources > 0 and table.concat(sources, ", ") or (#all > 0 and L.NO or L.NONE_YET)))
    -- 처음 난 오류만 글로 남으므로, 그 뒤 다른 곳의 오류는 곳별 횟수로 보인다.
    local errors = CountsBy(DeathLogDB.reads, "error")
    if #errors > 0 then
        print(L.CHECK_ERRORS:format(table.concat(errors, ", ")))
    end
    if DeathLogDB.lastError then
        print(L.CHECK_ERROR:format(DeathLogDB.lastError))
    end
end

-- Window.lua가 쓰는 것(L은 Window.lua가 읽힐 때 바로 쓴다)
ns.L = L
ns.Word = Word
ns.FullName = FullName
ns.LevelText = LevelText
ns.ClassColored = ClassColored
ns.IsHeal = IsHeal
ns.KillingHit = KillingHit
ns.HitName = HitName
ns.Commas = Commas
ns.Place = Place
ns.IsPlayerDeath = IsPlayerDeath
ns.Guarded = Guarded
ns.Say = Say
ns.MAX_DEATHS = MAX_DEATHS

SLASH_DEATHLOG1 = "/죽음"
SLASH_DEATHLOG2 = "/deathlog"
SlashCmdList.DEATHLOG = function(message)
    local command = strtrim(message or ""):lower()
    local number = tonumber(command)
    -- Window.lua를 읽지 못했으면(문법 오류 등) 창 함수가 없다. 명령어 글이 채팅창에 남지 않게 알린다.
    local hasWindow = ns.ToggleWindow ~= nil and ns.ShowDeathAt ~= nil
    if command == "check" or command == "확인" then
        ShowCheck()
    elseif not hasWindow and (command == "" or number) then
        Say(L.NO_WINDOW)
    elseif command == "" then
        ns.ToggleWindow()
    elseif number then
        local index = math.floor(number)
        if not ns.ShowDeathAt(index) then
            Say(L.NO_SUCH:format(index, #DeathLogDB.deaths))
        end
    else
        Say(L.HELP)
    end
end

-------------------------------------------------------------------------------
-- 설정 > 애드온 > Death Log: 죽으면 창 띄우기 켜기/끄기와 명령어 목록
-------------------------------------------------------------------------------
local function CreateSettingsPage()
    if not (Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory) then
        return
    end
    local page = CreateFrame("Frame")
    page.name = L.TITLE
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(L.TITLE)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.ABOUT)

    local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -16)
    local label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    label:SetText(L.NOTIFY)
    local note = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", label, "BOTTOMLEFT", 0, -3)
    note:SetTextColor(0.7, 0.7, 0.7)
    note:SetText(L.NOTIFY_NOTE)
    check:SetScript("OnClick", function(self)
        DeathLogDB.notify = self:GetChecked() and true or false
    end)

    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    heading:SetPoint("TOPLEFT", check, "BOTTOMLEFT", 4, -24)
    heading:SetText(L.COMMANDS_HEADING)
    local left = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    left:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", 0, -8)
    left:SetJustifyH("LEFT")
    left:SetSpacing(4)
    left:SetText(L.COMMAND_LIST)
    local right = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    right:SetPoint("TOPLEFT", left, "TOPLEFT", 160, 0)
    right:SetJustifyH("LEFT")
    right:SetSpacing(4)
    right:SetText(L.COMMAND_HELP)

    check:SetChecked(DeathLogDB.notify == true)
    page:SetScript("OnShow", function()
        check:SetChecked(DeathLogDB.notify == true)
    end)
    Settings.RegisterAddOnCategory(Settings.RegisterCanvasLayoutCategory(page, L.TITLE))
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_LOGIN")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("PLAYER_DEAD")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:RegisterEvent("NAME_PLATE_UNIT_REMOVED")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("UPDATE_MOUSEOVER_UNIT")
events:SetScript("OnEvent", function(self, event, first, second)
    if event == "ADDON_LOADED" then
        if first == ADDON_NAME then
            InitDB()
            CreateSettingsPage()
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif not DeathLogDB then
        return
    elseif event == "PLAYER_LOGIN" then
        Guarded("login", NotePlates)
        Guarded("login", NoteMeter)
        C_Timer.NewTicker(SCAN_SECONDS, Scan)
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if event == "PLAYER_ENTERING_WORLD" then
            enteredAt = GetTime()
            -- 새로 접속하면 죽음 기록 번호가 처음부터 다시 매겨질 수 있어서 지난번 번호를 잊는다(/reload는 그대로).
            if first == true and second ~= true then
                DeathLogDB.lastRecap = nil
            end
        end
        UpdateWatching()
    elseif event == "PLAYER_DEAD" then
        Guarded("death", OnDeath)
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        if Text(first) then
            plates[first] = true
            if watching then
                Guarded("note", NoteUnit, first, "plate")
            end
        end
    elseif event == "NAME_PLATE_UNIT_REMOVED" then
        if Text(first) then
            plates[first] = nil
        end
    elseif watching and event == "PLAYER_TARGET_CHANGED" then
        Guarded("note", NoteUnit, "target", "target")
    elseif watching and event == "UPDATE_MOUSEOVER_UNIT" then
        Guarded("note", NoteUnit, "mouseover", "mouseover")
    end
end)
