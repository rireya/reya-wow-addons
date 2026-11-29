-- Death Log: 죽을 때 근처에 있던 적 플레이어와 마지막에 맞은 공격을 남긴다.
-- 포에버는 전투 기록을 애드온에 주지 않아서 "누가 죽였나"를 바로 읽을 수 없다(docs/forever-api.md). 그래서
--   1) 평소에 이름표, 대상, 마우스오버, 주시로 보인 적 플레이어를 적어 두고(0.5초마다 나를 대상으로 잡았는지도 본다),
--   2) 죽으면 직전 60초 안에 본 적과, 게임 피해 미터의 죽음 기록(C_DamageMeter의 Deaths → C_DeathRecap)에서
--      마지막 공격 몇 개를 함께 저장한다.
-- 2026-11-29 처음 만들 때는 이 값들이 포에버에서 읽히는지 몰라서 DeathLogDB.reads에 센다(/죽음 확인).
-- 모의 시험: tests/DeathLog/test_death_log.py (함수 이름과 갈래가 같다).
local ADDON_NAME = ...

local SCAN_SECONDS = 0.5
-- 메모리에 두는 적 기록과, 죽을 때 저장하는 범위(죽기 직전 이만큼 안에 본 적)
local KEEP_SECONDS, WINDOW_SECONDS = 120, 60
local MAX_ENEMIES, MAX_DEATHS, MAX_HITS = 10, 100, 5
-- 채팅 둘째 줄에 이름을 쓰는 적 수(나머지는 "외 N명")와 /죽음 목록 수
local CHAT_NAMES, LIST_COUNT = 3, 5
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
    LAST_HIT = "last hit: %s",
    LAST_HIT_UNKNOWN = "last hit: unknown",
    MELEE = "Melee",
    HEAL = "Heal",
    UNKNOWN_SPELL = "Unknown attack",
    OVERKILL = "overkill %s",
    NEAR = "Nearby enemies: %s",
    NO_ENEMY = "No enemy players seen nearby",
    MORE = "+%d more",
    ON_ME = "targeting you",
    LIST_EMPTY = "No deaths recorded yet.",
    LIST_HEAD = "Recent deaths (details: /deathlog <number>)",
    LIST_ENEMIES = "%d enemies",
    LIST_ON_ME = "%s targeting you",
    LIST_NO_ENEMY = "no enemies seen",
    DETAIL_HEAD = "%d. %s %s (%s, level %s)",
    DETAIL_ENEMIES = "  Nearby enemies (%d):",
    DETAIL_SEEN = "seen %ds before",
    DETAIL_ON_ME = "targeting you %ds before",
    DETAIL_TARGETED = "you targeted them",
    DETAIL_HITS = "  Last hits:",
    DETAIL_NO_HITS = "  Last hits: no death recap (%s)",
    NO_SUCH = "There is no death #%d (recorded: %d).",
    CHECK_HEAD = "What was read (DeathLogDB.reads):",
    CHECK_DEATHS = "Deaths %d · death recap found %d, not found %d · damage meter: %s",
    CHECK_UNITS = "Player check read %d, hidden %d · attackable check read %d, hidden %d",
    CHECK_NAMES = "Enemy names read %d, hidden %d · guild read %d, hidden %d · targeting you read %d, hidden %d",
    CHECK_WHY = "Why a recap was not kept: %s",
    CHECK_FIELDS = "Recap fields: %s",
    CHECK_SOURCE = "Attacker name field: %s",
    CHECK_ERROR = "First error: %s",
    NONE_YET = "none yet",
    YES = "yes",
    NO = "no",
    UNKNOWN = "unknown",
    HELP = "/deathlog · /deathlog <number> · /deathlog check",
    ABOUT = "Remembers nearby enemy players and the last hits when you die.\n"
        .. "Shows two lines in your chat when enemy players were around.",
    NOTIFY = "Chat notice when you die",
    NOTIFY_NOTE = "Two lines in your own chat, only when enemy players were nearby.",
    COMMANDS_HEADING = "Commands",
    COMMAND_LIST = "/deathlog\n/deathlog <number>\n/deathlog check",
    COMMAND_HELP = "Recent deaths\nOne death in detail\nWhat could be read",
}
local KO = {
    -- PREFIX와 TITLE은 두 언어 모두 EN 값을 쓴다.
    LAST_HIT = "마지막 공격: %s",
    LAST_HIT_UNKNOWN = "마지막 공격: 알 수 없음",
    MELEE = "근접 공격",
    HEAL = "치유",
    UNKNOWN_SPELL = "알 수 없는 공격",
    OVERKILL = "넘침 %s",
    NEAR = "근처 적: %s",
    NO_ENEMY = "근처에서 본 적 플레이어 없음",
    MORE = "외 %d명",
    ON_ME = "나를 노림",
    LIST_EMPTY = "아직 기록한 죽음이 없습니다.",
    LIST_HEAD = "최근 죽음 (자세히: /죽음 번호)",
    LIST_ENEMIES = "적 %d명",
    LIST_ON_ME = "%s 나를 노림",
    LIST_NO_ENEMY = "근처 적 없음",
    DETAIL_HEAD = "%d. %s %s (%s, 레벨 %s)",
    DETAIL_ENEMIES = "  근처 적 %d명:",
    DETAIL_SEEN = "%d초 전에 봄",
    DETAIL_ON_ME = "%d초 전에 나를 노림",
    DETAIL_TARGETED = "내가 대상으로 잡음",
    DETAIL_HITS = "  마지막 공격:",
    DETAIL_NO_HITS = "  마지막 공격: 죽음 기록 없음 (%s)",
    NO_SUCH = "%d번째 기록이 없습니다 (기록 %d개).",
    CHECK_HEAD = "읽힌 것 (DeathLogDB.reads):",
    CHECK_DEATHS = "죽음 %d번 · 죽음 기록 찾음 %d번, 못 찾음 %d번 · 피해 미터: %s",
    CHECK_UNITS = "플레이어 판별 읽음 %d, 숨김 %d · 공격 가능 판별 읽음 %d, 숨김 %d",
    CHECK_NAMES = "적 이름 읽음 %d, 숨김 %d · 길드 읽음 %d, 숨김 %d · 나를 노림 읽음 %d, 숨김 %d",
    CHECK_WHY = "죽음 기록을 못 붙인 까닭: %s",
    CHECK_FIELDS = "죽음 기록의 칸: %s",
    CHECK_SOURCE = "때린 사람 이름 칸: %s",
    CHECK_ERROR = "처음 난 오류: %s",
    NONE_YET = "아직 없음",
    YES = "있음",
    NO = "없음",
    UNKNOWN = "모름",
    HELP = "/죽음 · /죽음 번호 · /죽음 확인",
    ABOUT = "죽었을 때 근처에 있던 적 플레이어와 마지막에 맞은 공격을 기록합니다.\n"
        .. "근처에 적 플레이어가 있었으면 내 채팅창에 두 줄로 알립니다.",
    NOTIFY = "죽으면 채팅으로 알림",
    NOTIFY_NOTE = "근처에 적 플레이어가 있었을 때만, 내 채팅창에 두 줄로 알립니다.",
    COMMANDS_HEADING = "명령어",
    COMMAND_LIST = "/죽음\n/죽음 번호\n/죽음 확인",
    COMMAND_HELP = "최근 죽음 보기\n그 기록 자세히 보기\n무엇이 읽혔는지 보기",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

local enemies = {}   -- [이름 성] = 적 기록 (시각은 GetTime 기준)
local plates = {}    -- [nameplateN] = true: 지금 보이는 이름표
local watching = false
local enteredAt = 0  -- 마지막 PLAYER_ENTERING_WORLD 시각 (GetTime)

local function Say(message)
    print(L.PREFIX .. message)
end

local function InitDB()
    DeathLogDB = DeathLogDB or {}
    DeathLogDB.deaths = DeathLogDB.deaths or {}
    DeathLogDB.reads = DeathLogDB.reads or {}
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
-- 직업, 종족, 레벨, 길드는 아직 모르면 볼 때마다 다시 읽는다(길드는 늦게 채워질 수 있다).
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
                level = e.level, guild = e.guild, ago = math.floor(now - e.last), onMeAgo = onMe,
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

-- "Arden Vale(도적 60 <길드>)": 이름은 직업 색
local function EnemyName(e)
    local parts = {}
    if e.class then
        table.insert(parts, e.class)
    end
    table.insert(parts, LevelText(e.level))
    if e.guild then
        table.insert(parts, "<" .. e.guild .. ">")
    end
    return ClassColored(e, FullName(e)) .. "(" .. table.concat(parts, " ") .. ")"
end

local function EnemyLabel(e)
    return EnemyName(e) .. (e.onMeAgo and (" " .. L.ON_ME) or "")
end

-- 채팅 둘째 줄: 이름은 CHAT_NAMES명까지, 나머지는 "외 N명"
local function NearLine(list)
    if #list == 0 then
        return L.NO_ENEMY
    end
    local names = {}
    for index = 1, math.min(#list, CHAT_NAMES) do
        names[index] = EnemyLabel(list[index])
    end
    local text = table.concat(names, " · ")
    if #list > CHAT_NAMES then
        text = text .. " " .. L.MORE:format(#list - CHAT_NAMES)
    end
    return L.NEAR:format(text)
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

-- 공격 하나: "사악한 일격 1,234". 기술 이름이 없으면 기술 번호로 찾고, 그래도 없으면 근접 공격이거나 알 수 없음
local function HitText(hit, withOverkill)
    local name = Word(hit.spellName)
    if not name and type(hit.spellId) == "number" and hit.spellId > 0 and C_Spell and C_Spell.GetSpellName then
        name = Word(C_Spell.GetSpellName(hit.spellId))
    end
    if not name and type(hit.event) == "string" and hit.event:find("SWING", 1, true) then
        name = L.MELEE
    end
    local text = name or L.UNKNOWN_SPELL
    if type(hit.amount) == "number" then
        text = text .. " " .. Commas(hit.amount)
    end
    if withOverkill and type(hit.overkill) == "number" and hit.overkill > 0 then
        text = text .. " (" .. L.OVERKILL:format(Commas(hit.overkill)) .. ")"
    end
    return text
end

local function Place(death)
    local zone = death.zone or ""
    if death.subzone and death.subzone ~= zone then
        return zone .. " · " .. death.subzone
    end
    return zone
end

-- 채팅 첫째 줄: "[Death Log] 엘윈 숲 · 골드샤이어 · 마지막 공격: 사악한 일격 1,234 (Arden Vale)"
local function FirstLine(death)
    local hit = KillingHit(death)
    local last = L.LAST_HIT_UNKNOWN
    if hit then
        local killer = Word(hit.sourceName)
        last = L.LAST_HIT:format(HitText(hit) .. (killer and (" (" .. killer .. ")") or ""))
    end
    return L.PREFIX .. Place(death) .. " · " .. last
end

-- 몹이나 낙사로 죽은 것은 알리지 않는다: 근처에 적 플레이어가 있었거나 마지막 공격이 플레이어일 때만.
local function ShouldAnnounce(death)
    if #death.enemies > 0 then
        return true
    end
    local hit = KillingHit(death)
    local guid = hit and Word(hit.sourceGUID)
    return guid ~= nil and guid:find("^Player") ~= nil
end

local function Announce(death)
    if DeathLogDB.notify and ShouldAnnounce(death) then
        print(FirstLine(death))
        print(NearLine(death.enemies))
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
            Announce(death)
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
    Announce(death)
end

-- 죽음 기록 읽기가 오류로 끝나도 채팅 알림은 낸다.
function RecapStep(death, clock, try)
    if not Guarded("recap", ReadRecap, death, clock, try) then
        death.recap = "error"
        Guarded("announce", Announce, death)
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
    C_Timer.After(RECAP_TRIES[1], function()
        RecapStep(death, now, 1)
    end)
end

local function EnemySummary(death)
    if #death.enemies == 0 then
        return L.LIST_NO_ENEMY
    end
    local text = L.LIST_ENEMIES:format(#death.enemies)
    local first = death.enemies[1]
    if first.onMeAgo then
        text = text .. ", " .. L.LIST_ON_ME:format(ClassColored(first, FullName(first)))
    end
    return text
end

local function ListDeaths()
    local deaths = DeathLogDB.deaths
    if #deaths == 0 then
        Say(L.LIST_EMPTY)
        return
    end
    Say(L.LIST_HEAD)
    for index = 1, math.min(#deaths, LIST_COUNT) do
        local death = deaths[index]
        local hit = KillingHit(death)
        print(("%d. %s %s · %s · %s"):format(index, date("%m/%d %H:%M", death.at), Place(death),
            hit and HitText(hit) or L.UNKNOWN_SPELL, EnemySummary(death)))
    end
end

local function ShowDeath(index)
    local deaths = DeathLogDB.deaths
    local death = deaths[index]
    if not death then
        Say(L.NO_SUCH:format(index, #deaths))
        return
    end
    Say(L.DETAIL_HEAD:format(index, date("%m/%d %H:%M", death.at), Place(death), death.who or "?",
        tostring(death.level or "?")))
    if #death.enemies > 0 then
        print(L.DETAIL_ENEMIES:format(#death.enemies))
        for _, e in ipairs(death.enemies) do
            local parts = { "  - " .. EnemyName(e) }
            if e.race then
                table.insert(parts, e.race)
            end
            table.insert(parts, L.DETAIL_SEEN:format(e.ago or 0))
            if e.onMeAgo then
                table.insert(parts, L.DETAIL_ON_ME:format(e.onMeAgo))
            end
            if e.targeted then
                table.insert(parts, L.DETAIL_TARGETED)
            end
            print(table.concat(parts, " · "))
        end
    end
    if death.hits and #death.hits > 0 then
        print(L.DETAIL_HITS)
        for _, hit in ipairs(death.hits) do
            local who = Word(hit.sourceName)
            local mark = IsHeal(hit) and (L.HEAL .. " ") or ""
            print("  - " .. mark .. HitText(hit, true) .. (who and (" · " .. who) or ""))
        end
    else
        print(L.DETAIL_NO_HITS:format(tostring(death.recap or "?")))
    end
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

-- 못 붙인 까닭별 횟수: "same 1, secret 2"
local function WhyCounts()
    local counts = {}
    for key, count in pairs(DeathLogDB.reads) do
        local why = key:match("%.recapWhy%.(.+)%.plain$")
        if why then
            counts[why] = (counts[why] or 0) + count
        end
    end
    local parts = {}
    for why, count in pairs(counts) do
        table.insert(parts, why .. " " .. count)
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
    local why = WhyCounts()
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
    if DeathLogDB.lastError then
        print(L.CHECK_ERROR:format(DeathLogDB.lastError))
    end
end

SLASH_DEATHLOG1 = "/죽음"
SLASH_DEATHLOG2 = "/deathlog"
SlashCmdList.DEATHLOG = function(message)
    local command = strtrim(message or ""):lower()
    local number = tonumber(command)
    if command == "" then
        ListDeaths()
    elseif command == "check" or command == "확인" then
        ShowCheck()
    elseif number then
        ShowDeath(math.floor(number))
    else
        Say(L.HELP)
    end
end

-------------------------------------------------------------------------------
-- 설정 > 애드온 > Death Log: 채팅 알림 켜기/끄기와 명령어 목록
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
