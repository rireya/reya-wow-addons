-- 포에버 탱커가 놓치기 쉬운 순간을 소리와 화면 글자로 알린다.
-- 전투 중 자동 공격이 꺼진 것과 탱킹 중인 대상을 마주 보지 않는 것(그 몹에게 등이나 옆을 맞는다),
-- 던전에서 전투 밖일 때 파티원 마나도 보여 준다.
-- 애드온은 전투 로그를 쓸 수 없고 이름표 유닛의 위협 값도 판단에 쓸 수 없어서,
-- 읽을 수 있는 파티원 위협 상태와 현재 대상의 위협 값만으로 판단한다.
-- 몹 위치도 읽을 수 없어서, 대상 방향은 내 공격이 방향 오류로 실패한 것으로 판단한다(CheckBehind).
local ADDON_NAME = ...

local SCAN_SECONDS = 0.25
local MESSAGE_SECONDS = 2.5
-- 위협이 오르내릴 때 같은 경보가 연달아 울리지 않게 한다.
local REPEAT_SECONDS = 3
-- 위협 경보는 대상을 바꿀 때마다 다시 판단해서, 던전에서 같은 파티원 경보가 5초에 3번 떴다.
local THREAT_REPEAT_SECONDS = 10
-- 오프탱 위협 사전 경보: 다른 탱커의 위협이 내 위협의 이 %에 닿으면 알리고, 아래 값 밑으로 내려가야 다시
-- 알린다. 근접은 110%에서 어그로를 가져가므로 90%면 20% 여유가 있다(2026-12-16 사용자: 뺏기기 전에 알려 줘).
local OFFTANK_WARN_PERCENT = 90
local OFFTANK_RESET_PERCENT = 80
local OFFTANK_REPEAT_SECONDS = 10
-- 내 위협 경보: 다른 탱커가 잡은 내 대상에서 내 위협이 그 탱커의 이 %에 닿으면 알린다. 오프탱 경보와 같은 값이다
-- (근접은 110%에서 가져가므로 20% 여유). 2026-12-16 사용자: "내가 다른 탱커의 어그로를 먹을 것 같을때".
local MY_THREAT_WARN_PERCENT = 90
local MY_THREAT_RESET_PERCENT = 80
local MY_THREAT_REPEAT_SECONDS = 10
-- 방어 물약 경보: 레이드에서 보스를 탱킹하는데 방어 물약 버프가 하나도 없으면 알린다(2026-12-16 사용자:
-- "쿨마다 먹어야 하는데 계속 놓치네"). 두 물약은 물약 재사용 대기를 함께 써서 둘을 늘 함께 둘 수는 없으므로,
-- 하나라도 있으면 조용하다. 아이템과 버프 짝은 SkillUpForever, 지속 시간은 클래식 값이고 버프를 읽으면 고친다.
local POTIONS = {
    { item = 13455, spell = 17540, duration = 120 },    -- 상급 돌방패 물약
    { item = 9036, spell = 11364, duration = 180 },     -- 마법 저항 물약
}
local POTION_COOLDOWN_SECONDS = 120
-- 버프가 없는 동안 글은 띄워 두고 소리만 이 간격으로 다시 낸다.
local POTION_REPEAT_SECONDS = 20
local BOSS_UNIT_COUNT = 5
-- 도발 직후 위협 값이 갱신되기를 기다리는 시간이다.
local TAUNT_CHECK_SECONDS = 0.8
local DEFAULT_WARN_PERCENT = 90
local MIN_WARN_PERCENT, MAX_WARN_PERCENT = 50, 100
-- 경보 뒤 이만큼 내려가야 다시 울린다.
local WARN_RESET_PERCENT = 15
local LOG_SIZE = 50
local FONT_SIZE = 26
local LINE_HEIGHT = 36
local LINE_COUNT = 6
-- 자동 공격이 꺼진 채 이만큼 지나야 알린다. 대상을 바꾸거나 기술을 쓰는 사이의 짧은 끊김은 넘긴다.
local ATTACK_OFF_SECONDS = 1.5
local AUTO_ATTACK = 6603
-- 대상이 내 앞쪽에 없으면(옆이나 뒤) 자동 공격과 기술이 이 오류로 실패한다. 오류 이름이자 게임 문구 이름이다.
-- 몹의 공격도 내 앞쪽에서 와야 막기·쳐내기가 되므로, 탱킹 중인 대상이 이렇게 실패하면 알린다. 경보 글은
-- 실제로 아는 것(대상을 마주 보지 않음)만 말한다(2026-11-28 사용자: "뒤를 맞는다기보다는 타겟을 잘못 바라보고
-- 있는거"). 처음 글은 "뒤를 맞는 중!"이었다.
local FACING_ERRORS = { ERR_BADATTACKFACING = true, SPELL_FAILED_UNIT_NOT_INFRONT = true }
-- 대상이 멀어서 실패한 것은 등을 맞는 것이 아니다.
local TOO_FAR_ERRORS = { ERR_BADATTACKPOS = true }
-- 던전에서 전투 밖일 때 경보 줄 아래에 파티원 마나를 한 줄로 보여 준다.
local PULL_FONT_SIZE = 18
local PULL_ROW_HEIGHT = PULL_FONT_SIZE + 4
local PULL_UPDATE_SECONDS = 0.5
-- 숨김 값은 글자 폭을 잴 수 없어서 마나 숫자 칸 폭을 정해 둔다. 숫자는 칸 오른쪽 끝에 붙이고
-- 글자 폭은 엔진이 맞추게 해서, 칸보다 길어도 잘리지 않는다(폭 48일 때 100%가 "10..."으로 잘렸다).
local PULL_VALUE_WIDTH = 60
-- 처음 자리는 경보 줄(여섯 줄) 바로 아래 가운데다. 옮기면 왼쪽 위 모서리로 저장한다.
local PULL_DEFAULT_POSITION = { point = "TOP", relPoint = "CENTER", x = 0, y = 166 }
local PREVIEW_SECONDS = 5
local MANA_LOW_PERCENT, MANA_MID_PERCENT = 30, 50
-- 포에버는 클래식 직업이라 전사와 도적만 마나가 없다.
local MANA_CLASSES = {
    PALADIN = true, PRIEST = true, SHAMAN = true, MAGE = true,
    WARLOCK = true, DRUID = true, HUNTER = true,
}
-- 물을 마실 때 붙는 "음료" 버프다. 등급마다 ID가 달라서 이름을 얻어 이름으로 찾는다.
local DRINK_SPELL_IDS = { 430, 431, 432, 1133, 1135, 1137 }
-- 곰 변신, 광포한 곰 변신, 방어 태세의 형상 ID다.
local TANK_FORMS = { [5] = true, [8] = true, [18] = true }
local RIGHTEOUS_FURY = 25780
-- 돌진 뒤 태세를 바꾸는 시간을 준 다음에 소리를 낸다.
local TANK_STATE_GRACE_SECONDS = 2
-- 직업별 도발 기술이다. 칸마다 그 기술의 등급별 ID이고(WhatsTraining 포에버 자료), 시전은 이름으로
-- 비교한다. 성기사는 포에버에 도발이 없다. 도발 실패와 어그로 뺏김은 사실만 알리고 쓸 도발은 말하지 않는다
-- (2026-12-15 사용자: "도발 실패 후 하는 행동은 굳이 언급할 필요 없고", 2026-12-16: "인계때는 도발하지
-- 않을거야 도발하라고 텍스트 쓰지마").
local TAUNTS = {
    WARRIOR = {
        { 355 },                                -- 도발
        { 694, 7400, 7402, 20559, 20560 },      -- 조롱의 일격
        { 1161 },                               -- 도전의 외침
    },
    DRUID = {
        { 6795 },                               -- 포효
        { 5209 },                               -- 도전의 포효
    },
}
-- UnitThreatSituation 값이다. 1은 탱커보다 위협이 높은 상태, 2 이상은 몹에게 맞는 상태다.
local STATUS_HAS_AGGRO = 2

-- 태세·버프 경고, 어그로 경보, 위협 경보, 도발 결과·어그로 뺏김, 자동 공격 꺼짐, 대상 방향 순서로 한 줄씩 나온다.
-- 딜러 어그로와 위협 경보까지 소리를 내면 던전에서 몇 초마다 울려서, 어그로는 힐러만 소리를 낸다.
-- 자동 공격 꺼짐도 소리를 내지 않는다. 대상 방향은 다른 경보와 헷갈리지 않게 자명종 소리를 쓴다
-- (그 소리가 없는 게임이면 공격대 경보 소리).
local ALERTS = {
    tankState = { line = 1, r = 1, g = 0.2, b = 0.2, combatSound = SOUNDKIT.RAID_WARNING },
    -- 방어 물약은 레이드에서만 떠서 파티 던전의 태세 경고와 겹치지 않는다. 할 일을 알리는 소리(준비 확인)와
    -- 다른 경보에 없는 보라를 쓴다.
    potion = { line = 1, r = 0.7, g = 0.45, b = 1, sound = SOUNDKIT.READY_CHECK },
    healerAggro = { line = 2, r = 1, g = 0.2, b = 0.2, sound = SOUNDKIT.RAID_WARNING },
    aggro = { line = 2, r = 1, g = 0.2, b = 0.2 },
    near = { line = 3, r = 1, g = 0.82, b = 0 },
    threat = { line = 3, r = 1, g = 0.82, b = 0 },
    tauntHit = { line = 4, r = 0.3, g = 1, b = 0.3 },
    -- 도발 경보는 공격대 경보 소리를 쓴다(2026-12-15 사용자 선택). 전에 쓴 보스 귓속말 소리
    -- (UI_RAID_BOSS_WHISPER_WARNING)는 포에버에서 음량 1%라 들리지 않았고, DBM이 보스 전투 동안 끈다.
    tauntMiss = { line = 4, r = 1, g = 0.2, b = 0.2, sound = SOUNDKIT.RAID_WARNING },
    -- 어그로 뺏김도 도발 실패처럼 급한 일이라 같은 소리를 낸다(글은 사실만, 도발 안내 없음).
    aggroLost = { line = 4, r = 1, g = 0.2, b = 0.2, sound = SOUNDKIT.RAID_WARNING },
    -- 뺏기기 전 경보라 뺏김(빨강, 공격대 경보)과 색·소리를 다르게 한다. 준비 확인 소리는 포에버에서 들린다(Polestar).
    offtank = { line = 4, r = 1, g = 0.5, b = 0, sound = SOUNDKIT.READY_CHECK },
    -- 다른 탱커의 도발 실패는 이미 일어난 일이라 공격대 경보 소리, 내 일(빨강)과 구분하게 분홍이다.
    otherTauntMiss = { line = 4, r = 1, g = 0.4, b = 0.8, sound = SOUNDKIT.RAID_WARNING },
    -- 내 위협 높음은 일어날 것 같은 일이라 오프탱 경보처럼 준비 확인 소리, 색은 하늘색이다.
    myThreat = { line = 4, r = 0.3, g = 0.8, b = 1, sound = SOUNDKIT.READY_CHECK },
    attackOff = { line = 5, r = 1, g = 0.2, b = 0.2 },
    behind = { line = 6, r = 1, g = 0.2, b = 0.2, sound = SOUNDKIT.ALARM_CLOCK_WARNING_3 or SOUNDKIT.RAID_WARNING },
}

local PARTY_UNITS, RAID_UNITS = {}, {}
for index = 1, 4 do
    PARTY_UNITS[index] = "party" .. index
end
for index = 1, 40 do
    RAID_UNITS[index] = "raid" .. index
end
-- 풀 체크에는 파티원 다음에 나도 넣는다.
local PULL_UNITS = {}
for index, unit in ipairs(PARTY_UNITS) do
    PULL_UNITS[index] = unit
end
table.insert(PULL_UNITS, "player")

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    PREFIX = "|cff33ff99[TankAlert]|r ",
    TITLE = "TankAlert",
    MEMBER = "Party member",
    NEAR_AGGRO = "%s about to pull aggro",
    AGGRO = "%s has aggro!",
    HEALER_AGGRO = "Healer %s has aggro!",
    THREAT = "%s at %d%% threat",
    TAUNT_HIT = "Taunt landed",
    TAUNT_FAILED = "Taunt failed!",
    AGGRO_LOST = "Aggro lost!",
    TANK_TAG = "(tank)",
    OFFTANK_NEAR = "Aggro risk! %s %d%%",
    OTHER_TAUNT_FAILED = "%s taunt failed!",
    MY_THREAT_HIGH = "My threat high! vs %s %d%%",
    ATTACK_OFF = "Auto attack off!",
    BEHIND = "Not facing target!",
    NOT_DEFENSIVE_STANCE = "Not in Defensive Stance!",
    NOT_BEAR_FORM = "Not in Bear Form!",
    NO_RIGHTEOUS_FURY = "No Righteous Fury!",
    DRINK_POTION = "Drink a defense potion!",
    TEST_HEALER_AGGRO = "Healer has aggro!",
    TEST_THREAT = "Party member at 92% threat",
    PULL_HINT = "Drag, then type /tankalert move to lock",
    OFFLINE = "Offline",
    DEAD = "Dead",
    DRINKING = "Drinking",
    PREVIEW_HEALER = "Healer",
    PREVIEW_MAGE = "Mage",
    PREVIEW_WARLOCK = "Warlock",
    PREVIEW_HUNTER = "Hunter",
    PREVIEW_YOU = "You",
    ON = "on",
    OFF = "off",
    YES = "yes",
    NO = "no",
    UNREADABLE = "unreadable",
    STATE_ACTIVE = "active",
    STATE_MISSING = "missing",
    MODE_AUTO = "Auto",
    MODE_ON = "Always on",
    MODE_OFF = "Off",
    MODE = "Mode: %s",
    STATUS_MODE = "Mode: %s, tank detected: %s",
    STATUS_ROLE = "Role: %s, stance/buff: %s",
    STATUS_WARN = "Threat alert at %s%%, unreadable reads: %d",
    STATUS_ALERTS = "Auto attack alert: %s, pull check list: %s",
    STATUS_BEHIND = "Facing alert: %s, facing errors read: %d, unreadable errors: %d",
    STATUS_LOST = "Aggro lost alert: %s, off-tank threat alert: %s",
    STATUS_OTHER = "Other tank taunt alert: %s, my threat alert: %s",
    STATUS_POTION = "Defense potion alert: %s",
    STATUS_COMMANDS = "/tankalert test, on, off, auto, warn <number>, attack, facing, lost, offtank, othertaunt, mythreat,"
        .. " potion, pull, move, move reset",
    WARN_SET = "Threat alert at %s%%",
    WARN_RANGE = "Enter a threat alert value between %d and %d.",
    ATTACK_ALERT_SET = "Auto attack alert: %s",
    BEHIND_ALERT_SET = "Facing alert: %s",
    LOST_ALERT_SET = "Aggro lost alert: %s",
    OFFTANK_ALERT_SET = "Off-tank threat alert: %s",
    OTHER_TAUNT_ALERT_SET = "Other tank taunt alert: %s",
    MY_THREAT_ALERT_SET = "My threat alert: %s",
    POTION_ALERT_SET = "Defense potion alert: %s",
    PULL_CHECK_SET = "Pull check list: %s",
    PULL_RESET = "Pull check reset to default (centered below alerts).",
    PULL_MOVE_AGAIN = "Drag the pull check, then type /tankalert move again to lock it.",
    PULL_LOCKED = "Pull check position locked.",
    PULL_MOVE = "Drag the pull check, then type /tankalert move to lock it.",
    IN_COMBAT = "Can't do this from here in combat. Use the /tankalert command.",
    ABOUT = "Alerts with sound and text when a party member pulls aggro or a taunt misses.\n"
        .. "Warns on auto attack off or wrong facing, and shows mana before pulls.",
    PREVIEW_BUTTON = "Preview alerts",
    MOVE_BUTTON = "Move pull check",
    RESET_BUTTON = "Reset pull check",
    MODE_HEADING = "When to alert",
    CHOICE_AUTO = "Auto (only while tanking)",
    WARN_HEADING = "Threat alert at",
    WARN_NOTE = "Alerts when a party member's threat reaches this %% of the pull line. (%d-%d%%)",
    ALERTS_HEADING = "Alerts",
    ATTACK_ALERT = "Auto attack alert",
    ATTACK_NOTE = "In combat, shows red text if auto attack is off for over %s seconds.",
    BEHIND_ALERT = "Facing alert",
    BEHIND_NOTE = "When standing, red text and sound if not facing your tank target.",
    LOST_ALERT = "Aggro lost alert",
    LOST_NOTE = "Red text and sound when someone takes the target you were tanking.",
    OFFTANK_ALERT = "Off-tank threat alert",
    OFFTANK_NOTE = "Orange text and sound when another tank reaches %d%% of your threat on your target.",
    OTHER_TAUNT_ALERT = "Other tank taunt alert",
    OTHER_TAUNT_NOTE = "Pink text and sound when a group member's taunt doesn't take their target in %s seconds.",
    MY_THREAT_ALERT = "My threat alert",
    MY_THREAT_NOTE = "Light blue text and sound when your threat reaches %d%% of the tank holding your target.",
    POTION_ALERT = "Defense potion alert",
    POTION_NOTE = "In raids, purple text and sound while tanking a boss with no Stoneshield or Magic Resistance.",
    PULL_CHECK = "Pull check list",
    PULL_NOTE = "Out of combat in dungeons, shows party mana as a vertical list.",
    COMMANDS_HEADING = "Commands",
    COMMAND_LIST = "/tankalert\n/tankalert test\n/tankalert auto · on · off\n/tankalert warn <number>\n"
        .. "/tankalert <alert>\n\n/tankalert move\n/tankalert move reset",
    COMMAND_HELP = "Show current status\nPreview alerts\nSet when to alert\nSet threat alert level\n"
        .. "Turn an alert on/off:\nattack, facing, lost, offtank, othertaunt, mythreat, potion, pull\n"
        .. "Move pull check (type again to lock)\nReset pull check position",
}
local KO = {
    -- PREFIX와 TITLE은 두 언어 모두 EN 값을 쓴다.
    MEMBER = "파티원",
    NEAR_AGGRO = "%s 어그로 직전",
    AGGRO = "%s 어그로!",
    HEALER_AGGRO = "힐러 %s 어그로!",
    THREAT = "%s 위협 %d%%",
    TAUNT_HIT = "도발 성공",
    TAUNT_FAILED = "도발 실패!",
    AGGRO_LOST = "어그로 뺏김!",
    TANK_TAG = "(탱커)",
    OFFTANK_NEAR = "어그로 위험! %s %d%%",
    OTHER_TAUNT_FAILED = "%s 도발 실패!",
    MY_THREAT_HIGH = "내 위협 높음! %s 대비 %d%%",
    ATTACK_OFF = "자동 공격 꺼짐!",
    BEHIND = "대상 방향 틀림!",
    NOT_DEFENSIVE_STANCE = "방어 태세 아님!",
    NOT_BEAR_FORM = "곰 변신 아님!",
    NO_RIGHTEOUS_FURY = "정의의 격노 없음!",
    DRINK_POTION = "방어 물약 먹어!",
    TEST_HEALER_AGGRO = "힐러 파티원 어그로!",
    TEST_THREAT = "파티원 위협 92%",
    PULL_HINT = "끌어서 옮긴 뒤 /tankalert move 로 고정",
    OFFLINE = "접속 끊김",
    DEAD = "죽음",
    DRINKING = "마시는 중",
    PREVIEW_HEALER = "힐러",
    PREVIEW_MAGE = "마법사",
    PREVIEW_WARLOCK = "흑마법사",
    PREVIEW_HUNTER = "사냥꾼",
    PREVIEW_YOU = "나",
    ON = "켬",
    OFF = "끔",
    YES = "예",
    NO = "아니오",
    UNREADABLE = "읽을 수 없음",
    STATE_ACTIVE = "있음",
    STATE_MISSING = "없음",
    MODE_AUTO = "자동",
    MODE_ON = "항상 켬",
    MODE_OFF = "끔",
    MODE = "모드: %s",
    STATUS_MODE = "모드: %s, 탱커 인식: %s",
    STATUS_ROLE = "역할: %s, 태세·버프: %s",
    STATUS_WARN = "위협 경보 기준: %s%%, 읽지 못한 값: %d회",
    STATUS_ALERTS = "자동 공격 꺼짐 경보: %s, 풀 체크 줄: %s",
    STATUS_BEHIND = "대상 방향 경보: %s, 방향 오류 읽음: %d회, 못 읽은 오류: %d회",
    STATUS_LOST = "어그로 뺏김 경보: %s, 오프탱 위협 경보: %s",
    STATUS_OTHER = "다른 탱커 도발 실패 경보: %s, 내 위협 경보: %s",
    STATUS_POTION = "방어 물약 경보: %s",
    STATUS_COMMANDS = "/tankalert test, on, off, auto, warn 숫자, attack, facing, lost, offtank, othertaunt, mythreat,"
        .. " potion, pull, move, move reset",
    WARN_SET = "위협 경보 기준: %s%%",
    WARN_RANGE = "위협 경보 기준은 %d에서 %d 사이로 입력해 주세요.",
    ATTACK_ALERT_SET = "자동 공격 꺼짐 경보: %s",
    BEHIND_ALERT_SET = "대상 방향 경보: %s",
    LOST_ALERT_SET = "어그로 뺏김 경보: %s",
    OFFTANK_ALERT_SET = "오프탱 위협 경보: %s",
    OTHER_TAUNT_ALERT_SET = "다른 탱커 도발 실패 경보: %s",
    MY_THREAT_ALERT_SET = "내 위협 경보: %s",
    POTION_ALERT_SET = "방어 물약 경보: %s",
    PULL_CHECK_SET = "풀 체크 줄: %s",
    PULL_RESET = "풀 체크를 처음 자리(경보 줄 아래 가운데)로 되돌렸습니다.",
    PULL_MOVE_AGAIN = "풀 체크를 끌어서 옮긴 뒤 /tankalert move 를 다시 입력하면 고정됩니다.",
    PULL_LOCKED = "풀 체크 자리를 고정했습니다.",
    PULL_MOVE = "풀 체크를 끌어서 옮긴 뒤 /tankalert move 를 입력하면 고정됩니다.",
    IN_COMBAT = "전투 중에는 여기서 실행할 수 없습니다. /tankalert 명령어를 써 주세요.",
    ABOUT = "파티원이 어그로를 가져가거나 도발이 빗나가면 소리와 화면 글자로 알립니다.\n"
        .. "자동 공격 꺼짐과 방향 틀림을 알리고, 던전에서 풀 전에 마나를 보여 줍니다.",
    PREVIEW_BUTTON = "경보 미리보기",
    MOVE_BUTTON = "풀 체크 위치 옮기기",
    RESET_BUTTON = "풀 체크 위치 처음으로",
    MODE_HEADING = "켜는 때",
    CHOICE_AUTO = "자동 (탱커일 때만)",
    WARN_HEADING = "위협 경보 기준",
    WARN_NOTE = "파티원의 위협이 어그로를 가져가는 선의 이 비율에 닿으면 알립니다. (%d~%d%%)",
    ALERTS_HEADING = "경보",
    ATTACK_ALERT = "자동 공격 꺼짐 경보",
    ATTACK_NOTE = "전투 중 자동 공격이 %s초 넘게 꺼져 있으면 빨간 글자로 알립니다.",
    BEHIND_ALERT = "대상 방향 경보",
    BEHIND_NOTE = "서 있을 때 탱킹 대상이 앞에 없으면 소리와 빨간 글자로 알립니다.",
    LOST_ALERT = "어그로 뺏김 경보",
    LOST_NOTE = "탱킹하던 대상을 남이 가져가면 소리와 빨간 글자로 알립니다.",
    OFFTANK_ALERT = "오프탱 위협 경보",
    OFFTANK_NOTE = "탱킹 중인 대상에서 다른 탱커의 위협이 내 위협의 %d%%에 닿으면 주황 글자와 소리로 알립니다.",
    OTHER_TAUNT_ALERT = "다른 탱커 도발 실패 경보",
    OTHER_TAUNT_NOTE = "다른 파티·공격대원이 도발하고 %s초 안에 그 대상을 잡지 못하면 분홍 글자와 소리로 알립니다.",
    MY_THREAT_ALERT = "내 위협 경보",
    MY_THREAT_NOTE = "다른 탱커가 잡은 내 대상에서 내 위협이 그 탱커의 %d%%에 닿으면 하늘색 글자와 소리로 알립니다.",
    POTION_ALERT = "방어 물약 경보",
    POTION_NOTE = "레이드에서 보스를 탱킹할 때 돌방패·마법 저항 물약 버프가 없으면 보라 글자와 소리로 알립니다.",
    PULL_CHECK = "풀 체크 줄",
    PULL_NOTE = "파티 던전에서 전투 밖일 때 파티원 마나를 세로 목록으로 보여 줍니다.",
    COMMANDS_HEADING = "명령어",
    COMMAND_LIST = "/tankalert\n/tankalert test\n/tankalert auto · on · off\n/tankalert warn 숫자\n"
        .. "/tankalert 경보 이름\n\n/tankalert move\n/tankalert move reset",
    COMMAND_HELP = "지금 상태 보기\n경보 미리보기\n켜는 때 바꾸기\n위협 경보 기준 바꾸기\n"
        .. "경보 켜기·끄기:\nattack, facing, lost, offtank, othertaunt, mythreat, potion, pull\n"
        .. "풀 체크 위치 옮기기 (다시 입력하면 고정)\n풀 체크 위치 처음으로",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

local PREVIEW_MEMBERS = {
    { name = L.PREVIEW_HEALER, value = 82, r = 0.2, g = 1, b = 0.2 },
    { name = L.PREVIEW_MAGE, value = 31, r = 1, g = 0.82, b = 0, note = "|cff66ccff" .. L.DRINKING .. "|r" },
    { name = L.PREVIEW_WARLOCK, value = 18, r = 1, g = 0.2, b = 0.2 },
    { name = L.PREVIEW_HUNTER, value = 100, r = 0.2, g = 1, b = 0.2 },
    { name = L.PREVIEW_YOU, value = 57, r = 0.2, g = 1, b = 0.2 },
}
-- 던전에서 탱커 역할인데 필요한 태세나 버프가 없을 때 보여 줄 문구다(WantsTankState).
local TANK_STATE_WARNINGS = {
    WARRIOR = L.NOT_DEFENSIVE_STANCE,
    DRUID = L.NOT_BEAR_FORM,
    PALADIN = L.NO_RIGHTEOUS_FURY,
}
local TANK_STATE_NAMES = { [true] = L.STATE_ACTIVE, [false] = L.STATE_MISSING }
local MODE_NAMES = { auto = L.MODE_AUTO, on = L.MODE_ON, off = L.MODE_OFF }

local members = {}
local aggroLevels = {}
local repeatUntil = {}
-- 내 직업의 도발 이름(모든 등급)
local tauntNames = {}
local targetWarned = false
-- 판단 중인 도발: 결과를 기다리는 끝 시각과 시전 시각
local tauntDeadline, tauntAt
-- 지금 대상을 내가 탱킹하는 것을 본 뒤인지. 그 뒤에 탱킹이 끝나면 어그로 뺏김이다.
local heldTarget = false
-- 오프탱 위협 경보: 이번에 문턱을 넘어 알렸는지, 그 글을 띄워 두었는지
local offtankWarned, offtankShown = false, false
-- 모든 직업의 도발 이름(다른 사람의 도발을 알아본다)과, 결과를 기다리는 다른 사람의 도발: 유닛 -> { deadline, guid }
local allTauntNames = {}
local otherTaunts = {}
-- 내 위협 경보: 이번에 문턱을 넘어 알렸는지, 그 글을 띄워 두었는지
local myThreatWarned, myThreatShown = false, false
-- 방어 물약 경보를 띄워 두었는지, 마지막 소리 시각, 마지막으로 방어 물약을 마신 시각(재사용 대기를 못 읽을 때 쓴다)
local potionShown, potionSoundAt, potionDrankAt = false, nil, nil
local tankStateShown = false
local tankStateSoundPlayed = false
local tankStateMissingSince
-- 정의의 격노가 끝나는 시각(GetTime 기준)과 지속 시간. 전투 중에는 버프를 읽을 수 없어서,
-- 읽을 수 있을 때 적어 둔 끝나는 시각이 지나면 없어진 것으로 본다. 0이면 끝나는 시각이 없는 버프다.
local furyExpires, furyDuration
local attacking = false
local attackOffSince
local attackOffShown = false
-- 마지막 방향 오류와 마지막 평타 시각(GetTime 기준)이다. 오류 뒤에 평타가 나갔으면 대상이 다시 앞에 있다.
local facingErrorAt, swingAt
local behindShown = false
-- 평타 신호(PLAYER_SWING, 포에버 전용)를 받는지. 받으면 자동 공격 중에는 평타가 다시 나갈 때까지 뒤로 본다.
local swingWatched = false
local drinkName
local pullUnits = {}
local nextPullUpdate = 0
local pullPreviewUntil = 0
local pullMoving = false
local _, playerClass = UnitClass("player")

local display = CreateFrame("Frame", nil, UIParent)
display:SetSize(800, LINE_HEIGHT * LINE_COUNT)
display:SetPoint("TOP", UIParent, "CENTER", 0, 386)
display:SetFrameStrata("HIGH")

local lines = {}
for index = 1, LINE_COUNT do
    local line = display:CreateFontString(nil, "OVERLAY")
    line:SetFont(GameFontNormal:GetFont(), FONT_SIZE, "OUTLINE")
    line:SetPoint("TOP", display, "TOP", 0, -(index - 1) * LINE_HEIGHT)
    lines[index] = line
end

-- 풀 체크는 파티원 한 명당 한 줄인 세로 목록이고 경보 줄과 따로 옮길 수 있다.
-- 던전에서는 파티원 마나가 숨김 값으로 온다. 숫자와 색을 Lua에서 글자로 합칠 수 없어서,
-- 줄마다 이름·마나·메모 칸을 두고 마나 칸은 엔진이 채운다.
local pullFrame = CreateFrame("Frame", nil, UIParent)
pullFrame:SetSize(1, PULL_ROW_HEIGHT)
pullFrame:SetFrameStrata("HIGH")
pullFrame:SetClampedToScreen(true)
pullFrame:SetMovable(true)
pullFrame:EnableMouse(false)
pullFrame:RegisterForDrag("LeftButton")
pullFrame:SetPoint(PULL_DEFAULT_POSITION.point, UIParent, PULL_DEFAULT_POSITION.relPoint,
    PULL_DEFAULT_POSITION.x, PULL_DEFAULT_POSITION.y)
pullFrame:Hide()

-- 옮기는 동안만 배경과 안내 글자를 보여 준다.
local pullBackground = pullFrame:CreateTexture(nil, "BACKGROUND")
pullBackground:SetPoint("TOPLEFT", pullFrame, "TOPLEFT", -6, 6)
pullBackground:SetPoint("BOTTOMRIGHT", pullFrame, "BOTTOMRIGHT", 6, -6)
pullBackground:SetColorTexture(0, 0, 0, 0.5)
pullBackground:Hide()

local pullHint = pullFrame:CreateFontString(nil, "OVERLAY")
pullHint:SetFont(GameFontNormal:GetFont(), 12, "OUTLINE")
pullHint:SetPoint("BOTTOMLEFT", pullFrame, "TOPLEFT", -6, 10)
pullHint:SetText(L.PULL_HINT)
pullHint:Hide()

local SEGMENT_PARTS = { "name", "value", "note" }
local pullSegments = {}

local function GetSegment(index)
    local segment = pullSegments[index]
    if not segment then
        segment = {}
        for _, part in ipairs(SEGMENT_PARTS) do
            local text = pullFrame:CreateFontString(nil, "OVERLAY")
            text:SetFont(GameFontNormal:GetFont(), PULL_FONT_SIZE, "OUTLINE")
            text:SetJustifyH("LEFT")
            segment[part] = text
        end
        pullSegments[index] = segment
    end
    return segment
end

-- 마나 비율(0~1)에 따라 30% 미만 빨강, 50% 미만 노랑, 그 위 초록을 엔진이 고른다.
-- 엘스미어 공격대 프레임의 체력 색과 같은 방식이라 숨김 값에도 쓸 수 있다.
local manaCurve
if C_CurveUtil and C_CurveUtil.CreateColorCurve and Enum.LuaCurveType then
    manaCurve = C_CurveUtil.CreateColorCurve()
    manaCurve:SetType(Enum.LuaCurveType.Step)
    manaCurve:AddPoint(0, CreateColor(1, 0.2, 0.2, 1))
    manaCurve:AddPoint(MANA_LOW_PERCENT / 100, CreateColor(1, 0.82, 0, 1))
    manaCurve:AddPoint(MANA_MID_PERCENT / 100, CreateColor(0.2, 1, 0.2, 1))
end

local function Say(message)
    print(L.PREFIX .. message)
end

local function InitDB()
    TankAlertDB = TankAlertDB or {}
    TankAlertDB.mode = TankAlertDB.mode or "auto"
    TankAlertDB.warnPercent = TankAlertDB.warnPercent or DEFAULT_WARN_PERCENT
    TankAlertDB.reads = TankAlertDB.reads or {}
    TankAlertDB.log = TankAlertDB.log or {}
    if TankAlertDB.attackAlert == nil then
        TankAlertDB.attackAlert = true
    end
    if TankAlertDB.behindAlert == nil then
        TankAlertDB.behindAlert = true
    end
    if TankAlertDB.lostAlert == nil then
        TankAlertDB.lostAlert = true
    end
    if TankAlertDB.offtankAlert == nil then
        TankAlertDB.offtankAlert = true
    end
    if TankAlertDB.otherTauntAlert == nil then
        TankAlertDB.otherTauntAlert = true
    end
    if TankAlertDB.myThreatAlert == nil then
        TankAlertDB.myThreatAlert = true
    end
    if TankAlertDB.potionAlert == nil then
        TankAlertDB.potionAlert = true
    end
    if TankAlertDB.pullCheck == nil then
        TankAlertDB.pullCheck = true
    end
end

-- 던전에서 값이 실제로 읽히는지 나중에 저장 파일로 확인할 수 있게 센다.
local function CountRead(name, value)
    local state = issecretvalue(value) and "secret" or value == nil and "empty" or "plain"
    local key = (IsInInstance() and "instance." or "world.") .. name .. "." .. state
    TankAlertDB.reads[key] = (TankAlertDB.reads[key] or 0) + 1
end

local function PlayAlertSound(sound)
    if sound then
        PlaySound(sound, "Master")
    end
end

-- silent면 소리 없이 글자만 보여 준다.
local function Present(kind, text, keepShown, silent)
    local alert = ALERTS[kind]
    local line = lines[alert.line]
    -- 한 줄을 여러 경보가 나눠 쓰므로(4번째 줄) 지금 어느 경보의 글인지 적어 둔다.
    line.kind = kind
    line:SetText(text)
    line:SetTextColor(alert.r, alert.g, alert.b)
    line:Show()
    if line.hideTimer then
        line.hideTimer:Cancel()
    end
    if not keepShown then
        line.hideTimer = C_Timer.NewTimer(MESSAGE_SECONDS, function()
            line:Hide()
        end)
    end
    if not silent then
        PlayAlertSound(alert.sound)
    end
end

-- delay는 도발 성공까지 걸린 ms다. 판단 시간(TAUNT_CHECK_SECONDS)이 맞는지 저장 파일로 본다.
local function ShowAlert(kind, text, keepShown, delay)
    Present(kind, text, keepShown)
    local log = TankAlertDB.log
    table.insert(log, {
        time = time(),
        kind = kind,
        text = text,
        delay = delay,
        instance = IsInInstance() and GetInstanceInfo() or nil,
    })
    if #log > LOG_SIZE then
        table.remove(log, 1)
    end
end

local function RoleOf(unit)
    local role = UnitGroupRolesAssigned(unit)
    if not issecretvalue(role) then
        return role
    end
end

local function HasTankAura()
    local aura = UnitHasEffectivelyTankAura("player")
    return not issecretvalue(aura) and aura and true or false
end

local function IsPlayerTank()
    return RoleOf("player") == "TANK" or TANK_FORMS[GetShapeshiftFormID()] == true or HasTankAura()
end

local function IsWatching()
    local mode = TankAlertDB.mode
    return mode == "on" or mode == "auto" and IsPlayerTank()
end

local function IsOtherPlayer(unit)
    if not UnitExists(unit) then
        return false
    end
    local isPlayer = UnitIsUnit(unit, "player")
    return issecretvalue(isPlayer) or not isPlayer
end

-- 다른 탱커는 몹을 잡고 있어도 경보 대상이 아니므로 뺀다.
local function CollectMembers()
    wipe(members)
    local units, count = PARTY_UNITS, GetNumSubgroupMembers()
    if IsInRaid() then
        units, count = RAID_UNITS, GetNumGroupMembers()
    end
    for index = 1, count do
        local unit = units[index]
        if IsOtherPlayer(unit) and RoleOf(unit) ~= "TANK" then
            table.insert(members, unit)
        end
    end
end

local function MemberLabel(unit)
    local name = UnitName(unit)
    if issecretvalue(name) or not name then
        return L.MEMBER
    end
    local _, class = UnitClass(unit)
    local color = not issecretvalue(class) and class and C_ClassColor.GetClassColor(class)
    return color and color:WrapTextInColorCode(name) or name
end

local function ReadAggroLevel(unit)
    local status = UnitThreatSituation(unit)
    CountRead("groupStatus", status)
    if issecretvalue(status) or status == nil then
        return 0
    end
    return math.min(status, STATUS_HAS_AGGRO)
end

-- 위협 표에 없으면 값이 비어 있다. 값을 읽을 수 없으면 첫 반환값이 false다.
local function ReadTargetThreat(unit)
    local isTanking, _, scaled = UnitDetailedThreatSituation(unit, "target")
    CountRead("targetThreat", scaled)
    if issecretvalue(isTanking) or issecretvalue(scaled) then
        return false
    end
    return true, isTanking, scaled
end

local function CanAlert(key, now, seconds)
    if now < (repeatUntil[key] or 0) then
        return false
    end
    repeatUntil[key] = now + seconds
    return true
end

local function AlertMember(unit, level, now)
    if not CanAlert(unit .. level, now, REPEAT_SECONDS) then
        return
    end
    if level < STATUS_HAS_AGGRO then
        ShowAlert("near", L.NEAR_AGGRO:format(MemberLabel(unit)))
    elseif RoleOf(unit) == "HEALER" then
        ShowAlert("healerAggro", L.HEALER_AGGRO:format(MemberLabel(unit)))
    else
        ShowAlert("aggro", L.AGGRO:format(MemberLabel(unit)))
    end
end

-- 몹 쪽 정보는 읽을 수 없어도 파티원 상태는 읽히므로, 어떤 몹이든 어그로가 넘어가면 잡힌다.
local function CheckMembers(now)
    for _, unit in ipairs(members) do
        local level = ReadAggroLevel(unit)
        if level > (aggroLevels[unit] or 0) then
            AlertMember(unit, level, now)
        end
        aggroLevels[unit] = level
    end
end

-- 위협 비율은 그 파티원이 어그로를 가져가는 선을 100으로 본 값이라 근접·원거리 차이가 들어 있다.
local function CheckTarget(now)
    local readable, isTanking = ReadTargetThreat("player")
    if not (readable and isTanking) then
        return
    end
    local topUnit, topPercent = nil, 0
    for _, unit in ipairs(members) do
        local memberReadable, _, scaled = ReadTargetThreat(unit)
        if memberReadable and scaled and scaled > topPercent then
            topUnit, topPercent = unit, scaled
        end
    end
    local warnPercent = TankAlertDB.warnPercent
    if topPercent < warnPercent - WARN_RESET_PERCENT then
        targetWarned = false
    elseif topPercent >= warnPercent and not targetWarned then
        targetWarned = true
        if CanAlert(topUnit .. "threat", now, THREAT_REPEAT_SECONDS) then
            ShowAlert("threat", L.THREAT:format(MemberLabel(topUnit), math.floor(topPercent)))
        end
    end
end

-- 읽은 정의의 격노 버프에서 끝나는 시각과 지속 시간을 적어 둔다. 버프가 없으면 끝나는 시각을 지운다.
local function NoteFury(aura)
    if not aura then
        furyExpires = nil
        return
    end
    local expires, duration = aura.expirationTime, aura.duration
    furyExpires = not issecretvalue(expires) and type(expires) == "number" and expires or nil
    if not issecretvalue(duration) and type(duration) == "number" and duration > 0 then
        furyDuration = duration
    end
end

-- 정의의 격노는 전투 중에 애드온이 읽을 수 없다. 읽지 못하면, 적어 둔 끝나는 시각이 지났을 때만
-- 없다(false)고 하고, 아니면 nil을 돌려주어 마지막 판단을 유지한다.
local function ReadRighteousFury()
    local allSecret = C_Secrets.ShouldAurasBeSecret()
    local spellSecret = C_Secrets.ShouldSpellAuraBeSecret(RIGHTEOUS_FURY)
    if not (issecretvalue(allSecret) or issecretvalue(spellSecret)) and allSecret == false and spellSecret == false then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, RIGHTEOUS_FURY)
        if ok and not issecretvalue(aura) then
            NoteFury(aura)
            return aura ~= nil
        end
    end
    if furyExpires and furyExpires > 0 and GetTime() >= furyExpires then
        return false
    end
    return nil
end

local function HasTankState()
    if playerClass == "PALADIN" then
        return ReadRighteousFury()
    end
    return TANK_FORMS[GetShapeshiftFormID()] == true
end

local function SetTankStateWarning(text)
    if text and not tankStateShown then
        tankStateShown = true
        ShowAlert("tankState", text, true)
    elseif not text and tankStateShown then
        tankStateShown = false
        -- 1번째 줄은 방어 물약 경보도 쓴다. 그 글은 두고 태세 경고일 때만 지운다.
        local line = lines[ALERTS.tankState.line]
        if line.kind == "tankState" then
            line:Hide()
        end
    end
end

-- 글자는 바로 보여 주되, 소리는 전투 중에 이 상태가 이어질 때 한 번만 낸다.
local function PlayMissingStateSound(now)
    if not (tankStateShown and InCombatLockdown()) then
        tankStateMissingSince, tankStateSoundPlayed = nil, false
        return
    end
    tankStateMissingSince = tankStateMissingSince or now
    if not tankStateSoundPlayed and now - tankStateMissingSince >= TANK_STATE_GRACE_SECONDS then
        tankStateSoundPlayed = true
        PlayAlertSound(ALERTS.tankState.combatSound)
    end
end

local function IsPlayerDead()
    local dead = UnitIsDeadOrGhost("player")
    return not issecretvalue(dead) and dead and true or false
end

-- 태세·버프를 볼 때인지. 모든 직업이 파티 던전에서 탱커 역할일 때만 보고, 죽어 있으면 걸 수 없으니
-- 보지 않는다. 2026-11-22에 성기사는 정의의 격노 특성 때문에 던전 밖에서도 보게 했다가, 다음 날
-- 사용자가 예전처럼 던전에서만 보면 된다고 해서 되돌렸다.
local function WantsTankState()
    if IsPlayerDead() then
        return false
    end
    local _, instanceType = IsInInstance()
    return instanceType == "party" and RoleOf("player") == "TANK"
end

local function CheckTankState(now)
    local warning = TANK_STATE_WARNINGS[playerClass]
    -- 죽으면 정의의 격노가 사라진다. 전투 중에 살아나 버프를 읽지 못해도 없는 것으로 보게 한다.
    if playerClass == "PALADIN" and IsPlayerDead() then
        furyExpires = GetTime()
    end
    if warning and WantsTankState() then
        local hasState = HasTankState()
        CountRead("tankState", hasState)
        if hasState ~= nil then
            SetTankStateWarning(not hasState and warning or nil)
        end
    else
        SetTankStateWarning(nil)
    end
    PlayMissingStateSound(now)
end

local function IsTargetDead()
    local dead = UnitIsDead("target")
    return not issecretvalue(dead) and dead
end

local function IsTrue(value)
    return not issecretvalue(value) and value and true or false
end

-- 방어 물약 버프가 있는지. 읽을 수 있으면 끝나는 시각과 지속 시간을 적어 둔다. 전투 중에는 버프가 숨김이라
-- 적어 둔 끝나는 시각(전투 전에 읽었거나 마신 때부터 잰 것)으로 판단한다. 정의의 격노와 같은 방법이다.
local function ReadPotionBuff(potion, now)
    local allSecret = C_Secrets.ShouldAurasBeSecret()
    local spellSecret = C_Secrets.ShouldSpellAuraBeSecret(potion.spell)
    if not (issecretvalue(allSecret) or issecretvalue(spellSecret)) and allSecret == false and spellSecret == false then
        local ok, aura = pcall(C_UnitAuras.GetPlayerAuraBySpellID, potion.spell)
        if ok and not issecretvalue(aura) then
            if not aura then
                potion.expires = nil
                return false
            end
            local expires, duration = aura.expirationTime, aura.duration
            if not issecretvalue(expires) and type(expires) == "number" and expires > 0 then
                potion.expires = expires
            end
            if not issecretvalue(duration) and type(duration) == "number" and duration > 0 then
                potion.duration = duration
            end
            return true
        end
    end
    return potion.expires ~= nil and now < potion.expires
end

-- 물약을 지금 마실 수 있는지. 두 물약은 재사용 대기를 함께 쓴다. 읽지 못하면 마지막으로 방어 물약을 마신
-- 때부터 POTION_COOLDOWN_SECONDS로 본다(다른 물약을 마신 것은 그때 모른다). 읽히는지 게임에서 보려고 센다.
local function PotionReady(now)
    for _, potion in ipairs(POTIONS) do
        local start, duration, enable = C_Container.GetItemCooldown(potion.item)
        CountRead("potionCooldown", duration)
        if not (issecretvalue(start) or issecretvalue(duration) or issecretvalue(enable))
            and type(start) == "number" and type(duration) == "number" then
            -- enable이 꺼져 있으면 재사용 대기가 전투가 끝난 뒤에 시작한다(지금은 마실 수 없다).
            if enable == 0 or enable == false then
                return false
            end
            return not (duration > 0 and start + duration > now)
        end
    end
    return not potionDrankAt or now >= potionDrankAt + POTION_COOLDOWN_SECONDS
end

-- 가방에 방어 물약이 하나라도 있는지. 읽지 못하면 있는 것으로 본다.
local function HasPotions()
    for _, potion in ipairs(POTIONS) do
        local count = C_Item.GetItemCount(potion.item)
        if issecretvalue(count) or type(count) ~= "number" or count > 0 then
            return true
        end
    end
    return false
end

-- 보스를 내가 탱킹 중인지. 보스 유닛(boss1~5)이 있으면 그것을, 아니면 분류가 worldboss인 지금 대상을 본다.
-- 포에버에서 보스 유닛이 생기는지, 레이드 보스가 worldboss로 읽히는지 몰라서 대상 분류를 센다.
local function IsTankingBoss()
    for index = 1, BOSS_UNIT_COUNT do
        local unit = "boss" .. index
        if UnitExists(unit) and IsTrue((UnitDetailedThreatSituation("player", unit))) then
            return true
        end
    end
    if not UnitExists("target") then
        return false
    end
    local class = UnitClassification("target")
    CountRead("targetClass", class)
    if issecretvalue(class) or class ~= "worldboss" then
        return false
    end
    return IsTrue((UnitDetailedThreatSituation("player", "target")))
end

-- 버프가 없는 동안 글을 띄워 두고, 소리는 나타날 때와 그 뒤 POTION_REPEAT_SECONDS마다 낸다. 기록은 처음 한 번.
local function SetPotionWarning(show, now)
    if show and not potionShown then
        potionShown, potionSoundAt = true, now
        ShowAlert("potion", L.DRINK_POTION, true)
    elseif show and now - potionSoundAt >= POTION_REPEAT_SECONDS then
        potionSoundAt = now
        PlayAlertSound(ALERTS.potion.sound)
    elseif not show and potionShown then
        potionShown = false
        local line = lines[ALERTS.potion.line]
        if line.kind == "potion" then
            line:Hide()
        end
    end
end

-- 자동 공격을 켜고 끌 때 PLAYER_ENTER_COMBAT, PLAYER_LEAVE_COMBAT이 온다. 놓친 경우를 위해 지금 상태도 함께 본다.
local function IsAutoAttacking()
    if attacking then
        return true
    end
    return IsTrue(C_Spell.IsCurrentSpell and C_Spell.IsCurrentSpell(AUTO_ATTACK))
end

local function HasHostileTarget()
    return UnitExists("target") and IsTrue(UnitCanAttack("player", "target")) and not IsTargetDead()
end

local function SetAttackWarning(show)
    if show and not attackOffShown then
        attackOffShown = true
        ShowAlert("attackOff", L.ATTACK_OFF, true)
    elseif not show and attackOffShown then
        attackOffShown = false
        lines[ALERTS.attackOff.line]:Hide()
    end
end

-- 전투 중에 때릴 수 있는 대상이 있는데 자동 공격이 꺼져 있으면, 잠깐 기다렸다가 알린다.
local function CheckAutoAttack(now)
    local inCombat = IsTrue(UnitAffectingCombat("player"))
    local missing = TankAlertDB.attackAlert and IsWatching() and inCombat and HasHostileTarget()
        and not IsAutoAttacking()
    if not missing then
        attackOffSince = nil
        SetAttackWarning(false)
        return
    end
    attackOffSince = attackOffSince or now
    if now - attackOffSince >= ATTACK_OFF_SECONDS then
        SetAttackWarning(true)
    end
end

-- 오류가 names에 든 것인지. 오류 이름을 먼저 보고, 못 얻으면 글을 게임 문구와 비교한다. 숨김 값은 비교하지 않는다.
local function ErrorIn(names, messageType, message)
    if GetGameMessageInfo and not issecretvalue(messageType) and type(messageType) == "number" then
        local ok, name = pcall(GetGameMessageInfo, messageType)
        if ok and not issecretvalue(name) and name and names[name] then
            return true
        end
    end
    if issecretvalue(message) or type(message) ~= "string" then
        return false
    end
    for key in pairs(names) do
        if message == _G[key] then
            return true
        end
    end
    return false
end

-- 빨간 오류는 모두 여기로 온다. 오류 글이 읽히는지와 방향 오류 수를 센다(/tankalert 에 나온다).
local function OnErrorMessage(messageType, message)
    CountRead("errorMessage", message)
    if ErrorIn(FACING_ERRORS, messageType, message) then
        CountRead("facingError", message)
        facingErrorAt = GetTime()
    elseif ErrorIn(TOO_FAR_ERRORS, messageType, message) then
        facingErrorAt = nil
    end
end

-- 방향 오류 뒤에 평타가 나갔으면 대상이 다시 앞에 있다. 오류는 대상이 앞에서 벗어날 때 한 번만 올 수 있어서,
-- 평타 신호를 받으면 자동 공격 중에는 평타가 다시 나갈 때까지 뒤로 본다. 그 밖에는 오류 뒤 잠깐만 본다.
local function IsTargetBehind(now)
    if not facingErrorAt or (swingAt or 0) > facingErrorAt then
        return false
    end
    return now - facingErrorAt < MESSAGE_SECONDS or swingWatched and IsAutoAttacking()
end

-- 움직이는 중에는 알리지 않는다. 몹을 끌고 자리를 옮길 때 대상이 뒤에 있는 것은 일부러다.
local function IsMoving()
    local speed = GetUnitSpeed("player")
    return not issecretvalue(speed) and type(speed) == "number" and speed > 0
end

local function SetBehindWarning(show, now)
    if show and not behindShown then
        behindShown = true
        -- 섰다 움직이기를 되풀이해도 소리와 기록은 REPEAT_SECONDS에 한 번만 낸다.
        if CanAlert("behind", now, REPEAT_SECONDS) then
            ShowAlert("behind", L.BEHIND, true)
        else
            Present("behind", L.BEHIND, true, true)
        end
    elseif not show and behindShown then
        behindShown = false
        lines[ALERTS.behind.line]:Hide()
    end
end

-- 탱킹 중인 대상이 내 앞에 없는 동안 빨간 글자를 띄워 둔다. 소리는 나타날 때 낸다.
local function CheckBehind(now)
    local show = false
    if TankAlertDB.behindAlert and IsWatching() and IsTargetBehind(now) and HasHostileTarget()
        and not IsMoving() then
        local readable, isTanking = ReadTargetThreat("player")
        show = readable and isTanking and true or false
    end
    SetBehindWarning(show, now)
end

local function LoadDrinkName()
    for _, spellID in ipairs(DRINK_SPELL_IDS) do
        local name = C_Spell.GetSpellName(spellID)
        if name then
            drinkName = name
            return
        end
    end
end

-- 곡선을 받는 호출까지 보호 안에서 한다. 실패하면 흰색으로 둔다.
local function ApplyManaColor(text, unit)
    text:SetTextColor(UnitPowerPercent(unit, Enum.PowerType.Mana, true, manaCurve):GetRGB())
end

-- 던전에서는 전투 밖에서도 파티원 마나가 숨김 값으로 왔다(2026-11-11, 이름 옆 ?).
-- 비교하지 않고 숫자와 색을 엔진에 넘긴다. 읽을 방법이 없으면 false를 돌려준다.
local function FillManaValue(text, unit)
    if not (UnitPowerPercent and CurveConstants) then
        return false
    end
    local percent = UnitPowerPercent(unit, Enum.PowerType.Mana, true, CurveConstants.ScaleTo100)
    CountRead("partyMana", percent)
    if not issecretvalue(percent) and percent == nil then
        return false
    end
    text:SetFormattedText("%d%%", percent)
    local colored = false
    if manaCurve then
        colored = pcall(ApplyManaColor, text, unit)
    end
    if not colored then
        text:SetTextColor(1, 1, 1)
    end
    return true
end

local function IsDrinking(unit)
    if not (drinkName and C_UnitAuras.GetAuraDataBySpellName) then
        return false
    end
    local ok, aura = pcall(C_UnitAuras.GetAuraDataBySpellName, unit, drinkName, "HELPFUL")
    if not ok then
        return false
    end
    CountRead("partyDrink", aura)
    if issecretvalue(aura) then
        return false
    end
    return aura ~= nil
end

-- 마나를 쓰지 않는 파티원과 곰·표범 변신 중인 드루이드는 뺀다.
local function UsesMana(unit)
    local _, class = UnitClass(unit)
    if issecretvalue(class) or not MANA_CLASSES[class] then
        return false
    end
    local powerType = UnitPowerType(unit)
    return not (class == "DRUID" and not issecretvalue(powerType) and powerType ~= Enum.PowerType.Mana)
end

local function FillSegment(segment, unit)
    segment.name:SetText(MemberLabel(unit))
    segment.note:SetText("")
    segment.hasValue = false
    local connected = UnitIsConnected(unit)
    if not issecretvalue(connected) and not connected then
        segment.note:SetText("|cff999999" .. L.OFFLINE .. "|r")
    elseif IsTrue(UnitIsDeadOrGhost(unit)) then
        segment.note:SetText("|cff999999" .. L.DEAD .. "|r")
    elseif not FillManaValue(segment.value, unit) then
        segment.note:SetText("?")
    else
        segment.hasValue = true
        if IsDrinking(unit) then
            segment.note:SetText("|cff66ccff" .. L.DRINKING .. "|r")
        end
    end
end

-- 이름 칸 폭을 가장 긴 이름에 맞춰 마나 숫자가 세로로 줄을 맞추게 한다. 이름과 메모는 보통
-- 글자라 폭을 잴 수 있고, 마나 칸만 고정 폭이다. 숫자가 없는 줄(죽음, 접속 끊김, ?)은 메모가
-- 숫자 자리에 온다.
local function LayoutPull(count)
    local nameWidth, noteWidth = 0, 0
    for index = 1, count do
        local segment = pullSegments[index]
        nameWidth = math.max(nameWidth, segment.name:GetStringWidth())
        if (segment.note:GetText() or "") ~= "" then
            noteWidth = math.max(noteWidth, segment.note:GetStringWidth())
        end
    end
    local valueX = nameWidth + 8
    for index, segment in ipairs(pullSegments) do
        local shown = index <= count
        local note = shown and segment.note:GetText() or ""
        local y = -(index - 1) * PULL_ROW_HEIGHT
        segment.name:SetShown(shown)
        segment.value:SetShown(shown and segment.hasValue)
        segment.note:SetShown(note ~= "")
        if shown then
            segment.name:ClearAllPoints()
            segment.name:SetPoint("TOPLEFT", pullFrame, "TOPLEFT", 0, y)
            segment.value:ClearAllPoints()
            segment.value:SetPoint("TOPRIGHT", pullFrame, "TOPLEFT", valueX + PULL_VALUE_WIDTH, y)
            segment.note:ClearAllPoints()
            segment.note:SetPoint("TOPLEFT", pullFrame, "TOPLEFT",
                segment.hasValue and valueX + PULL_VALUE_WIDTH + 6 or valueX, y)
        end
    end
    local width = valueX + PULL_VALUE_WIDTH + (noteWidth > 0 and noteWidth + 6 or 0)
    pullFrame:SetSize(width, math.max(count, 1) * PULL_ROW_HEIGHT)
    pullFrame:SetShown(count > 0 or pullMoving)
end

local function IsPullCheckTime()
    local _, instanceType = IsInInstance()
    return TankAlertDB.pullCheck and IsWatching() and instanceType == "party"
        and IsInGroup() and not IsInRaid() and not IsTrue(UnitAffectingCombat("player"))
end

local HEALER_FIRST = { true, false }

-- 던전에서 전투 밖일 때만 마나를 쓰는 파티원과 나를 힐러부터 한 줄에 한 명씩 보여 준다.
local function UpdatePullCheck(now)
    if pullMoving or now < pullPreviewUntil or now < nextPullUpdate then
        return
    end
    nextPullUpdate = now + PULL_UPDATE_SECONDS
    if not IsPullCheckTime() then
        pullFrame:Hide()
        return
    end
    wipe(pullUnits)
    for _, healer in ipairs(HEALER_FIRST) do
        for _, unit in ipairs(PULL_UNITS) do
            if UnitExists(unit) and (RoleOf(unit) == "HEALER") == healer and UsesMana(unit) then
                table.insert(pullUnits, unit)
            end
        end
    end
    for index, unit in ipairs(pullUnits) do
        FillSegment(GetSegment(index), unit)
    end
    LayoutPull(#pullUnits)
end

local function PreviewPullCheck()
    pullPreviewUntil = GetTime() + PREVIEW_SECONDS
    for index, member in ipairs(PREVIEW_MEMBERS) do
        local segment = GetSegment(index)
        segment.name:SetText(member.name)
        segment.value:SetFormattedText("%d%%", member.value)
        segment.value:SetTextColor(member.r, member.g, member.b)
        segment.note:SetText(member.note or "")
        segment.hasValue = true
    end
    LayoutPull(#PREVIEW_MEMBERS)
end

local function PlacePullFrame()
    local position = TankAlertDB.pullPosition or PULL_DEFAULT_POSITION
    pullFrame:ClearAllPoints()
    pullFrame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

-- 내용에 따라 폭과 높이가 바뀌어도 자리가 흔들리지 않게 왼쪽 위 모서리로 저장한다.
local function SavePullPosition()
    local left, top = pullFrame:GetLeft(), pullFrame:GetTop()
    if left and top then
        TankAlertDB.pullPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    end
    PlacePullFrame()
end

pullFrame:SetScript("OnDragStart", function(self)
    self:StartMoving()
end)
pullFrame:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    SavePullPosition()
end)

-- 옮기는 동안은 가장 긴 경우인 예시 다섯 줄(파티원 넷과 나)을 보여 주어 차지할 크기를 가늠하게 한다.
local function SetPullMoving(moving)
    pullMoving = moving
    pullFrame:EnableMouse(moving)
    pullBackground:SetShown(moving)
    pullHint:SetShown(moving)
    if moving then
        PreviewPullCheck()
    else
        pullPreviewUntil, nextPullUpdate = 0, 0
        pullFrame:Hide()
    end
end

-- 지금 대상을 탱킹 중인 다른 파티·공격대원. 없으면 대상의 대상(펫이나 NPC일 수 있다).
local function FindTargetHolder()
    local units, count = PARTY_UNITS, GetNumSubgroupMembers()
    if IsInRaid() then
        units, count = RAID_UNITS, GetNumGroupMembers()
    end
    for index = 1, count do
        local unit = units[index]
        if IsOtherPlayer(unit) then
            local readable, isTanking = ReadTargetThreat(unit)
            if readable and isTanking then
                return unit
            end
        end
    end
    if IsOtherPlayer("targettarget") then
        return "targettarget"
    end
end

-- 다른 탱커가 가져가도 똑같이 알리되 이름 뒤에 (탱커)를 붙인다(2026-12-15 사용자 선택).
local function HolderLabel(unit)
    local label = MemberLabel(unit)
    if RoleOf(unit) == "TANK" then
        return label .. " " .. L.TANK_TAG
    end
    return label
end

-- 전투 로그로 저항을 볼 수 없어서, 도발 뒤에도 내가 탱킹 중이 아니면 실패로 판단한다.
local function CheckTaunt(now)
    if not tauntDeadline then
        return
    end
    local readable, isTanking = ReadTargetThreat("player")
    if readable and isTanking then
        tauntDeadline = nil
        ShowAlert("tauntHit", L.TAUNT_HIT, false, math.floor((now - tauntAt) * 1000 + 0.5))
    elseif now >= tauntDeadline then
        tauntDeadline = nil
        -- 실패를 알렸으니 같은 뺏김을 어그로 뺏김으로 또 울리지 않는다.
        heldTarget = false
        if readable and not IsTargetDead() then
            ShowAlert("tauntMiss", L.TAUNT_FAILED)
        end
    end
end

-- 지금 대상을 내가 탱킹하다가 아니게 되면 바로 알린다. 위협 표에서 아예 빠졌으면(몹이 돌아감, 위협이 지워짐)
-- 가져간 사람이 보일 때만 알린다. 이미 도발을 눌러 결과를 기다리는 중이면 그 결과만 알린다.
local function CheckAggroLost(now)
    if not (TankAlertDB.lostAlert and IsWatching() and IsTrue(UnitAffectingCombat("player"))
        and HasHostileTarget() and not IsPlayerDead()) then
        heldTarget = false
        return
    end
    if tauntDeadline then
        return
    end
    local readable, isTanking = ReadTargetThreat("player")
    if not readable then
        return
    end
    if isTanking then
        heldTarget = true
        return
    end
    if not heldTarget then
        return
    end
    local holder = FindTargetHolder()
    if isTanking == nil and not holder then
        return
    end
    heldTarget = false
    local text = L.AGGRO_LOST
    if holder then
        text = text .. " " .. HolderLabel(holder)
    end
    -- 어그로가 오가도 소리와 기록은 REPEAT_SECONDS에 한 번만 내고, 그 사이에는 글자만 바꾼다.
    if CanAlert("aggroLost", now, REPEAT_SECONDS) then
        ShowAlert("aggroLost", text)
    else
        Present("aggroLost", text, false, true)
    end
end

-- 오프탱 위협 경보를 내린다. 같은 줄에 다른 경보(어그로 뺏김 등)가 떠 있으면 그 글은 둔다.
local function ReleaseOfftank()
    offtankWarned = false
    if offtankShown then
        offtankShown = false
        local line = lines[ALERTS.offtank.line]
        if line.kind == "offtank" then
            line:Hide()
        end
    end
end

-- 지금 대상을 내가 탱킹하는 동안 역할 TANK인 다른 사람의 위협이 내 위협의 OFFTANK_WARN_PERCENT에 닿으면
-- 뺏기기 전에 알린다(2026-12-16 사용자: 오프탱에게 뺏긴 뒤면 이미 문제다). 다섯째 값 raw(위협 값)로
-- 직접 비율을 잰다. 셋째·넷째 값(scaled, rawPct)은 포에버에서 120~255로 읽혀 믿기 어렵다.
-- 떠 있는 동안 숫자를 고치되, 같은 줄의 다른 경보는 새로 넘을 때만 덮는다.
local function CheckOfftank(now)
    if not (TankAlertDB.offtankAlert and IsWatching() and IsInGroup() and IsTrue(UnitAffectingCombat("player"))
        and HasHostileTarget() and not IsPlayerDead()) then
        ReleaseOfftank()
        return
    end
    local isTanking, _, _, _, myRaw = UnitDetailedThreatSituation("player", "target")
    if not (IsTrue(isTanking) and not issecretvalue(myRaw) and type(myRaw) == "number" and myRaw > 0) then
        ReleaseOfftank()
        return
    end
    local units, count = PARTY_UNITS, GetNumSubgroupMembers()
    if IsInRaid() then
        units, count = RAID_UNITS, GetNumGroupMembers()
    end
    local topUnit, topPercent = nil, 0
    for index = 1, count do
        local unit = units[index]
        if IsOtherPlayer(unit) and RoleOf(unit) == "TANK" then
            local _, _, _, _, raw = UnitDetailedThreatSituation(unit, "target")
            CountRead("offtankThreat", raw)
            if not issecretvalue(raw) and type(raw) == "number" then
                local percent = raw * 100 / myRaw
                if percent > topPercent then
                    topUnit, topPercent = unit, percent
                end
            end
        end
    end
    local line = lines[ALERTS.offtank.line]
    if topUnit and topPercent >= OFFTANK_WARN_PERCENT then
        local text = L.OFFTANK_NEAR:format(MemberLabel(topUnit), math.floor(topPercent))
        if not offtankWarned then
            offtankWarned, offtankShown = true, true
            -- 소리와 기록은 한 사람당 OFFTANK_REPEAT_SECONDS에 한 번, 그 사이에 다시 넘으면 글자만.
            if CanAlert(topUnit .. "offtank", now, OFFTANK_REPEAT_SECONDS) then
                ShowAlert("offtank", text, true)
            else
                Present("offtank", text, true, true)
            end
        elseif line.kind == "offtank" or not line:IsShown() then
            offtankShown = true
            Present("offtank", text, true, true)
        end
    elseif topPercent < OFFTANK_RESET_PERCENT then
        ReleaseOfftank()
    elseif offtankShown and line.kind == "offtank" then
        Present("offtank", L.OFFTANK_NEAR:format(MemberLabel(topUnit), math.floor(topPercent)), true, true)
    end
end

-- 레이드에서 전투 중 보스를 탱킹하는데 방어 물약 버프가 하나도 없고, 물약을 마실 수 있고 가방에 있으면 알린다.
-- 버프는 볼 때가 아니어도 틱마다 읽어서, 전투 전에 마신 물약의 끝나는 시각을 적어 둔다.
local function CheckPotion(now)
    local active = false
    for _, potion in ipairs(POTIONS) do
        if ReadPotionBuff(potion, now) then
            active = true
        end
    end
    local _, instanceType = IsInInstance()
    local show = TankAlertDB.potionAlert and IsWatching() and instanceType == "raid"
        and IsTrue(UnitAffectingCombat("player")) and not IsPlayerDead() and IsTankingBoss()
    if show then
        show = not active and PotionReady(now) and HasPotions()
    end
    SetPotionWarning(show and true or false, now)
end

-- 다른 파티·공격대원이 도발을 쓰면 결과를 기다린다. 공격대에서는 같은 시전이 같은 조의 partyN으로도 와서,
-- 파티에서는 partyN, 공격대에서는 raidN만 본다. 역할은 보지 않는다(도발을 쓴 것이 탱킹하려 한 것이다).
-- 다른 사람의 기술 번호가 포에버에서 읽히는지 게임에서 확인하려고 센다.
local function OnGroupSpellSucceeded(unit, spellID)
    if type(unit) ~= "string" or not unit:match(IsInRaid() and "^raid%d+$" or "^party%d+$") then
        return
    end
    if TankAlertDB.mode == "off" or not TankAlertDB.otherTauntAlert or not IsOtherPlayer(unit) then
        return
    end
    CountRead("groupCastSpellID", spellID)
    if issecretvalue(spellID) then
        return
    end
    local name = C_Spell.GetSpellName(spellID)
    if not (name and allTauntNames[name]) then
        return
    end
    local target = unit .. "target"
    if not (UnitExists(target) and IsTrue(UnitCanAttack(unit, target))) then
        return
    end
    -- 이미 탱킹 중인 몹에게 쓴 도발은 결과를 판단할 수 없다. 위협 표에 없으면(nil) 판단한다.
    local isTanking = UnitDetailedThreatSituation(unit, target)
    if issecretvalue(isTanking) or isTanking then
        return
    end
    local guid = UnitGUID(target)
    otherTaunts[unit] = {
        deadline = GetTime() + TAUNT_CHECK_SECONDS,
        guid = not issecretvalue(guid) and guid or nil,
    }
end

-- 내 도발과 같이, 도발 뒤에도 그 사람이 자기 대상을 탱킹 중이 아니면 실패로 본다. 글은 사실만 쓴다.
-- 그 사이에 대상을 바꿨거나(GUID가 읽힐 때만 비교) 대상이 죽었거나 값이 숨김이면 조용히 버린다.
local function CheckOtherTaunts(now)
    for unit, taunt in pairs(otherTaunts) do
        local target = unit .. "target"
        local active = TankAlertDB.otherTauntAlert and IsWatching() and UnitExists(target)
        if active and taunt.guid then
            local guid = UnitGUID(target)
            if not issecretvalue(guid) and guid ~= taunt.guid then
                active = false
            end
        end
        local isTanking
        if active then
            isTanking = UnitDetailedThreatSituation(unit, target)
        end
        if not active or issecretvalue(isTanking) or isTanking then
            otherTaunts[unit] = nil
        elseif now >= taunt.deadline then
            otherTaunts[unit] = nil
            if not IsTrue(UnitIsDead(target)) then
                local text = L.OTHER_TAUNT_FAILED:format(HolderLabel(unit))
                if CanAlert(unit .. "otherTaunt", now, REPEAT_SECONDS) then
                    ShowAlert("otherTauntMiss", text)
                else
                    Present("otherTauntMiss", text, false, true)
                end
            end
        end
    end
end

-- 내 위협 경보를 내린다. 같은 줄에 다른 경보가 떠 있으면 그 글은 둔다.
local function ReleaseMyThreat()
    myThreatWarned = false
    if myThreatShown then
        myThreatShown = false
        local line = lines[ALERTS.myThreat.line]
        if line.kind == "myThreat" then
            line:Hide()
        end
    end
end

-- 내가 탱킹하지 않는 내 대상을 역할 TANK인 다른 사람이 잡고 있을 때, 내 raw 위협이 그 사람 raw의
-- MY_THREAT_WARN_PERCENT에 닿으면 알린다. 내 도발 결과를 기다리는 중이면(일부러 가져오는 중) 보지 않는다.
-- 같은 줄에 다른 경보(어그로 뺏김, 도발 실패)가 떠 있으면 덮지 않고, 그 글이 사라진 뒤에 띄우며 그때 소리를 낸다.
local function CheckMyThreat(now)
    if not (TankAlertDB.myThreatAlert and IsWatching() and IsInGroup() and IsTrue(UnitAffectingCombat("player"))
        and HasHostileTarget() and not IsPlayerDead()) or tauntDeadline then
        ReleaseMyThreat()
        return
    end
    local isTanking, _, _, _, myRaw = UnitDetailedThreatSituation("player", "target")
    if issecretvalue(isTanking) or isTanking or issecretvalue(myRaw) or type(myRaw) ~= "number" or myRaw <= 0 then
        ReleaseMyThreat()
        return
    end
    local units, count = PARTY_UNITS, GetNumSubgroupMembers()
    if IsInRaid() then
        units, count = RAID_UNITS, GetNumGroupMembers()
    end
    local holder, holderRaw
    for index = 1, count do
        local unit = units[index]
        if IsOtherPlayer(unit) and RoleOf(unit) == "TANK" then
            local tanking, _, _, _, raw = UnitDetailedThreatSituation(unit, "target")
            if IsTrue(tanking) then
                CountRead("myThreatHolder", raw)
                if not issecretvalue(raw) and type(raw) == "number" and raw > 0 then
                    holder, holderRaw = unit, raw
                end
                break
            end
        end
    end
    if not holder then
        ReleaseMyThreat()
        return
    end
    local percent = myRaw * 100 / holderRaw
    local line = lines[ALERTS.myThreat.line]
    if percent >= MY_THREAT_WARN_PERCENT then
        if line.kind == "myThreat" or not line:IsShown() then
            local text = L.MY_THREAT_HIGH:format(MemberLabel(holder), math.floor(percent))
            if not myThreatWarned then
                myThreatWarned, myThreatShown = true, true
                -- 소리와 기록은 한 사람당 MY_THREAT_REPEAT_SECONDS에 한 번, 그 사이에 다시 넘으면 글자만.
                if CanAlert(holder .. "myThreat", now, MY_THREAT_REPEAT_SECONDS) then
                    ShowAlert("myThreat", text, true)
                else
                    Present("myThreat", text, true, true)
                end
            else
                myThreatShown = true
                Present("myThreat", text, true, true)
            end
        end
    elseif percent < MY_THREAT_RESET_PERCENT then
        ReleaseMyThreat()
    elseif myThreatShown and line.kind == "myThreat" then
        Present("myThreat", L.MY_THREAT_HIGH:format(MemberLabel(holder), math.floor(percent)), true, true)
    end
end

local function OnSpellSucceeded(spellID)
    CountRead("castSpellID", spellID)
    if TankAlertDB.mode == "off" or issecretvalue(spellID) then
        return
    end
    -- 전투 중에는 버프를 읽을 수 없으므로 시전 성공으로 판단한다. 끝나는 시각도 다시 잡는다
    -- (지속 시간을 아직 모르면 비워 두고, 다음에 읽을 때 채운다).
    if spellID == RIGHTEOUS_FURY then
        furyExpires = furyDuration and GetTime() + furyDuration or nil
        SetTankStateWarning(nil)
        return
    end
    -- 방어 물약: 전투 중에는 버프를 읽을 수 없어서, 마신 때부터 지속 시간만큼 있는 것으로 본다.
    for _, potion in ipairs(POTIONS) do
        if spellID == potion.spell then
            local now = GetTime()
            potion.expires = now + potion.duration
            potionDrankAt = now
            SetPotionWarning(false, now)
            return
        end
    end
    local name = C_Spell.GetSpellName(spellID)
    if not (name and tauntNames[name]) then
        return
    end
    -- 이미 탱킹 중인 몹에게 쓴 도발은 결과를 판단할 수 없다.
    local readable, isTanking = ReadTargetThreat("player")
    if readable and not isTanking and UnitCanAttack("player", "target") then
        tauntAt = GetTime()
        tauntDeadline = tauntAt + TAUNT_CHECK_SECONDS
    end
end

local function Scan()
    if TankAlertDB.mode == "off" then
        SetTankStateWarning(nil)
        SetAttackWarning(false)
        SetBehindWarning(false)
        heldTarget = false
        ReleaseOfftank()
        ReleaseMyThreat()
        wipe(otherTaunts)
        SetPotionWarning(false, GetTime())
        if not pullMoving then
            pullFrame:Hide()
        end
        return
    end
    local now = GetTime()
    CheckTaunt(now)
    CheckAggroLost(now)
    CheckOfftank(now)
    CheckOtherTaunts(now)
    CheckMyThreat(now)
    CheckTankState(now)
    CheckPotion(now)
    CheckAutoAttack(now)
    CheckBehind(now)
    UpdatePullCheck(now)
    if IsInGroup() and IsWatching() then
        CollectMembers()
        CheckMembers(now)
        CheckTarget(now)
    end
end

local function LoadTauntNames()
    for class, taunts in pairs(TAUNTS) do
        for _, ranks in ipairs(taunts) do
            for _, spellID in ipairs(ranks) do
                local name = C_Spell.GetSpellName(spellID)
                if name then
                    allTauntNames[name] = true
                    if class == playerClass then
                        tauntNames[name] = true
                    end
                end
            end
        end
    end
end

local function ShowTest()
    Present("healerAggro", L.TEST_HEALER_AGGRO)
    C_Timer.After(1, function()
        Present("threat", L.TEST_THREAT)
    end)
    C_Timer.After(2, function()
        Present("tauntMiss", L.TAUNT_FAILED)
    end)
    C_Timer.After(3, function()
        Present("tankState", TANK_STATE_WARNINGS[playerClass] or TANK_STATE_WARNINGS.WARRIOR)
    end)
    -- 실제로는 자동 공격 꺼짐과 대상 방향은 전투 중에만, 풀 체크 줄은 전투 밖에서만 나온다.
    C_Timer.After(4, function()
        Present("attackOff", L.ATTACK_OFF)
        PreviewPullCheck()
    end)
    C_Timer.After(5, function()
        Present("behind", L.BEHIND)
    end)
    -- 도발 줄(4번째)의 다른 경보다. 2초의 도발 실패가 사라진 뒤에 나온다.
    C_Timer.After(6, function()
        Present("aggroLost", L.AGGRO_LOST .. " " .. L.MEMBER .. " " .. L.TANK_TAG)
    end)
    -- 오프탱 위협 경보는 실제로는 뺏기기 전에 나온다. 6초의 어그로 뺏김을 덮는다.
    C_Timer.After(7, function()
        Present("offtank", L.OFFTANK_NEAR:format(L.MEMBER, 92))
    end)
    -- 다른 탱커 도발 실패와 내 위협 높음도 같은 줄이다.
    C_Timer.After(8, function()
        Present("otherTauntMiss", L.OTHER_TAUNT_FAILED:format(L.MEMBER .. " " .. L.TANK_TAG))
    end)
    C_Timer.After(9, function()
        Present("myThreat", L.MY_THREAT_HIGH:format(L.MEMBER, 92))
    end)
    -- 방어 물약은 실제로는 레이드 보스 전투에서만, 1번째 줄(3초의 태세 경고 자리)에 나온다.
    C_Timer.After(10, function()
        Present("potion", L.DRINK_POTION)
    end)
end

local function SetWarnPercent(percent)
    if percent and percent >= MIN_WARN_PERCENT and percent <= MAX_WARN_PERCENT then
        TankAlertDB.warnPercent = percent
        Say(L.WARN_SET:format(percent))
    else
        Say(L.WARN_RANGE:format(MIN_WARN_PERCENT, MAX_WARN_PERCENT))
    end
end

local function ShowStatus()
    local unreadable, facingErrors, unreadableErrors = 0, 0, 0
    for key, count in pairs(TankAlertDB.reads) do
        if key:find(".secret", 1, true) then
            unreadable = unreadable + count
        end
        if key:find(".facingError.", 1, true) then
            facingErrors = facingErrors + count
        elseif key:find(".errorMessage.secret", 1, true) then
            unreadableErrors = unreadableErrors + count
        end
    end
    Say(L.STATUS_MODE:format(MODE_NAMES[TankAlertDB.mode], IsPlayerTank() and L.YES or L.NO))
    Say(L.STATUS_ROLE:format(RoleOf("player") or L.UNREADABLE,
        TANK_STATE_NAMES[HasTankState()] or L.UNREADABLE))
    Say(L.STATUS_WARN:format(TankAlertDB.warnPercent, unreadable))
    Say(L.STATUS_ALERTS:format(TankAlertDB.attackAlert and L.ON or L.OFF,
        TankAlertDB.pullCheck and L.ON or L.OFF))
    Say(L.STATUS_BEHIND:format(TankAlertDB.behindAlert and L.ON or L.OFF, facingErrors, unreadableErrors))
    Say(L.STATUS_LOST:format(TankAlertDB.lostAlert and L.ON or L.OFF, TankAlertDB.offtankAlert and L.ON or L.OFF))
    Say(L.STATUS_OTHER:format(TankAlertDB.otherTauntAlert and L.ON or L.OFF,
        TankAlertDB.myThreatAlert and L.ON or L.OFF))
    Say(L.STATUS_POTION:format(TankAlertDB.potionAlert and L.ON or L.OFF))
    Say(L.STATUS_COMMANDS)
end

SLASH_TANKALERT1 = "/tankalert"
SlashCmdList.TANKALERT = function(message)
    local command, value = strsplit(" ", strtrim(message or ""):lower(), 2)
    if MODE_NAMES[command] then
        TankAlertDB.mode = command
        Say(L.MODE:format(MODE_NAMES[command]))
    elseif command == "warn" then
        SetWarnPercent(tonumber(value))
    elseif command == "test" then
        ShowTest()
    elseif command == "attack" then
        TankAlertDB.attackAlert = not TankAlertDB.attackAlert
        Say(L.ATTACK_ALERT_SET:format(TankAlertDB.attackAlert and L.ON or L.OFF))
    elseif command == "facing" or command == "behind" then   -- behind는 처음 이름이라 그대로 받는다
        TankAlertDB.behindAlert = not TankAlertDB.behindAlert
        Say(L.BEHIND_ALERT_SET:format(TankAlertDB.behindAlert and L.ON or L.OFF))
    elseif command == "lost" then
        TankAlertDB.lostAlert = not TankAlertDB.lostAlert
        Say(L.LOST_ALERT_SET:format(TankAlertDB.lostAlert and L.ON or L.OFF))
    elseif command == "offtank" then
        TankAlertDB.offtankAlert = not TankAlertDB.offtankAlert
        Say(L.OFFTANK_ALERT_SET:format(TankAlertDB.offtankAlert and L.ON or L.OFF))
    elseif command == "othertaunt" then
        TankAlertDB.otherTauntAlert = not TankAlertDB.otherTauntAlert
        Say(L.OTHER_TAUNT_ALERT_SET:format(TankAlertDB.otherTauntAlert and L.ON or L.OFF))
    elseif command == "mythreat" then
        TankAlertDB.myThreatAlert = not TankAlertDB.myThreatAlert
        Say(L.MY_THREAT_ALERT_SET:format(TankAlertDB.myThreatAlert and L.ON or L.OFF))
    elseif command == "potion" then
        TankAlertDB.potionAlert = not TankAlertDB.potionAlert
        Say(L.POTION_ALERT_SET:format(TankAlertDB.potionAlert and L.ON or L.OFF))
    elseif command == "pull" then
        TankAlertDB.pullCheck = not TankAlertDB.pullCheck
        Say(L.PULL_CHECK_SET:format(TankAlertDB.pullCheck and L.ON or L.OFF))
    elseif command == "move" and value == "reset" then
        TankAlertDB.pullPosition = nil
        PlacePullFrame()
        Say(L.PULL_RESET)
    elseif command == "move" then
        SetPullMoving(not pullMoving)
        if pullMoving then
            Say(L.PULL_MOVE_AGAIN)
        else
            Say(L.PULL_LOCKED)
        end
    else
        ShowStatus()
    end
end

-------------------------------------------------------------------------------
-- 설정 > 애드온 > 탱커 알림 (TankAlert)
-- 켜는 때, 위협 경보 기준, 경보 켜기·끄기를 여기서 바꾼다. 화면에 무언가를 띄우는 버튼은
-- 블리자드 설정 창을 먼저 닫고 다음 프레임에 실행한다(EllesmereUI와 같은 방식).
-- 화면은 만들 때 다 채운다(설정 창이 처음 보일 때 OnShow만으로는 비어 보인다는
-- ForeverDungeonJournal의 메모를 따랐다).
-------------------------------------------------------------------------------
local SETTINGS_NAME = L.TITLE
local MODE_CHOICES = {
    { mode = "auto", label = L.CHOICE_AUTO },
    { mode = "on", label = L.MODE_ON },
    { mode = "off", label = L.MODE_OFF },
}
local WARN_STEP = 5

local function FromSettings(action)
    return function()
        if InCombatLockdown() then
            Say(L.IN_COMBAT)
            return
        end
        if SettingsPanel and SettingsPanel:IsShown() then
            HideUIPanel(SettingsPanel)
        end
        C_Timer.After(0, action)
    end
end

local function PageButton(page, text, width, onClick)
    local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    button:SetSize(width, 24)
    button:SetText(text)
    button:SetScript("OnClick", onClick)
    return button
end

-- 체크 상자와 이름, 있으면 그 아래 설명 한 줄.
local function PageCheck(page, label, note)
    local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    check:SetSize(26, 26)
    check.label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
    check.label:SetText(label)
    if note then
        local small = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        small:SetPoint("TOPLEFT", check.label, "BOTTOMLEFT", 0, -3)
        small:SetTextColor(0.7, 0.7, 0.7)
        small:SetText(note)
    end
    return check
end

local function PageHeading(page, text, anchor, x, y)
    local heading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    heading:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, y)
    heading:SetText(text)
    return heading
end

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
    about:SetText(L.ABOUT)

    -- 화면에서 보는 것
    local preview = PageButton(page, L.PREVIEW_BUTTON, 140, FromSettings(ShowTest))
    preview:SetPoint("TOPLEFT", about, "BOTTOMLEFT", 0, -16)
    local move = PageButton(page, L.MOVE_BUTTON, 160, FromSettings(function()
        if not pullMoving then
            SetPullMoving(true)
        end
        Say(L.PULL_MOVE)
    end))
    move:SetPoint("LEFT", preview, "RIGHT", 8, 0)
    local reset = PageButton(page, L.RESET_BUTTON, 170, function()
        TankAlertDB.pullPosition = nil
        PlacePullFrame()
        Say(L.PULL_RESET)
    end)
    reset:SetPoint("LEFT", move, "RIGHT", 8, 0)

    -- 켜는 때: 셋 중 하나만 고른다.
    local modeHeading = PageHeading(page, L.MODE_HEADING, preview, 0, -24)
    local modeChecks, previous = {}, nil
    for _, choice in ipairs(MODE_CHOICES) do
        local check = PageCheck(page, choice.label)
        if previous then
            check:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
        else
            check:SetPoint("TOPLEFT", modeHeading, "BOTTOMLEFT", -4, -6)
        end
        check.mode = choice.mode
        check:SetScript("OnClick", function(self)
            TankAlertDB.mode = self.mode
            for _, other in ipairs(modeChecks) do
                other:SetChecked(other.mode == TankAlertDB.mode)
            end
        end)
        table.insert(modeChecks, check)
        previous = check
    end

    -- 위협 경보 기준: 5씩 올리고 내린다.
    local warnHeading = PageHeading(page, L.WARN_HEADING, modeChecks[1], 4, -16)
    local minus = PageButton(page, "-", 28)
    minus:SetPoint("LEFT", warnHeading, "RIGHT", 12, 0)
    local warnValue = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    warnValue:SetPoint("LEFT", minus, "RIGHT", 6, 0)
    warnValue:SetWidth(44)
    warnValue:SetJustifyH("CENTER")
    local plus = PageButton(page, "+", 28)
    plus:SetPoint("LEFT", warnValue, "RIGHT", 6, 0)
    local warnNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    warnNote:SetPoint("TOPLEFT", warnHeading, "BOTTOMLEFT", 0, -10)
    warnNote:SetTextColor(0.7, 0.7, 0.7)
    warnNote:SetText(L.WARN_NOTE:format(MIN_WARN_PERCENT, MAX_WARN_PERCENT))
    local function StepWarn(delta)
        local percent = TankAlertDB.warnPercent + delta
        TankAlertDB.warnPercent = math.max(MIN_WARN_PERCENT, math.min(MAX_WARN_PERCENT, percent))
        warnValue:SetText(TankAlertDB.warnPercent .. "%")
    end
    minus:SetScript("OnClick", function()
        StepWarn(-WARN_STEP)
    end)
    plus:SetScript("OnClick", function()
        StepWarn(WARN_STEP)
    end)

    -- 경보 켜기·끄기
    local alertsHeading = PageHeading(page, L.ALERTS_HEADING, warnNote, 0, -18)
    local attack = PageCheck(page, L.ATTACK_ALERT, L.ATTACK_NOTE:format(ATTACK_OFF_SECONDS))
    attack:SetPoint("TOPLEFT", alertsHeading, "BOTTOMLEFT", -4, -6)
    attack:SetScript("OnClick", function(self)
        TankAlertDB.attackAlert = self:GetChecked() and true or false
    end)
    local behind = PageCheck(page, L.BEHIND_ALERT, L.BEHIND_NOTE)
    behind:SetPoint("TOPLEFT", attack, "BOTTOMLEFT", 0, -14)
    behind:SetScript("OnClick", function(self)
        TankAlertDB.behindAlert = self:GetChecked() and true or false
    end)
    local lost = PageCheck(page, L.LOST_ALERT, L.LOST_NOTE)
    lost:SetPoint("TOPLEFT", behind, "BOTTOMLEFT", 0, -14)
    lost:SetScript("OnClick", function(self)
        TankAlertDB.lostAlert = self:GetChecked() and true or false
    end)
    local offtank = PageCheck(page, L.OFFTANK_ALERT, L.OFFTANK_NOTE:format(OFFTANK_WARN_PERCENT))
    offtank:SetPoint("TOPLEFT", lost, "BOTTOMLEFT", 0, -14)
    offtank:SetScript("OnClick", function(self)
        TankAlertDB.offtankAlert = self:GetChecked() and true or false
    end)
    local otherTaunt = PageCheck(page, L.OTHER_TAUNT_ALERT, L.OTHER_TAUNT_NOTE:format(TAUNT_CHECK_SECONDS))
    otherTaunt:SetPoint("TOPLEFT", offtank, "BOTTOMLEFT", 0, -14)
    otherTaunt:SetScript("OnClick", function(self)
        TankAlertDB.otherTauntAlert = self:GetChecked() and true or false
    end)
    local myThreat = PageCheck(page, L.MY_THREAT_ALERT, L.MY_THREAT_NOTE:format(MY_THREAT_WARN_PERCENT))
    myThreat:SetPoint("TOPLEFT", otherTaunt, "BOTTOMLEFT", 0, -14)
    myThreat:SetScript("OnClick", function(self)
        TankAlertDB.myThreatAlert = self:GetChecked() and true or false
    end)
    local potion = PageCheck(page, L.POTION_ALERT, L.POTION_NOTE)
    potion:SetPoint("TOPLEFT", myThreat, "BOTTOMLEFT", 0, -14)
    potion:SetScript("OnClick", function(self)
        TankAlertDB.potionAlert = self:GetChecked() and true or false
    end)
    local pull = PageCheck(page, L.PULL_CHECK, L.PULL_NOTE)
    pull:SetPoint("TOPLEFT", potion, "BOTTOMLEFT", 0, -14)
    pull:SetScript("OnClick", function(self)
        TankAlertDB.pullCheck = self:GetChecked() and true or false
    end)

    -- 명령어: 왼쪽 칸(명령)과 오른쪽 칸(설명)을 같은 줄 간격으로 맞춘다.
    local commandsHeading = PageHeading(page, L.COMMANDS_HEADING, pull, 4, -20)
    local left = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    left:SetPoint("TOPLEFT", commandsHeading, "BOTTOMLEFT", 0, -8)
    left:SetJustifyH("LEFT")
    left:SetSpacing(4)
    left:SetText(L.COMMAND_LIST)
    local right = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    right:SetPoint("TOPLEFT", left, "TOPLEFT", 200, 0)
    right:SetJustifyH("LEFT")
    right:SetSpacing(4)
    right:SetText(L.COMMAND_HELP)

    local function Sync()
        for _, check in ipairs(modeChecks) do
            check:SetChecked(check.mode == TankAlertDB.mode)
        end
        warnValue:SetText(TankAlertDB.warnPercent .. "%")
        attack:SetChecked(TankAlertDB.attackAlert == true)
        behind:SetChecked(TankAlertDB.behindAlert == true)
        lost:SetChecked(TankAlertDB.lostAlert == true)
        offtank:SetChecked(TankAlertDB.offtankAlert == true)
        otherTaunt:SetChecked(TankAlertDB.otherTauntAlert == true)
        myThreat:SetChecked(TankAlertDB.myThreatAlert == true)
        potion:SetChecked(TankAlertDB.potionAlert == true)
        pull:SetChecked(TankAlertDB.pullCheck == true)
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
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("PLAYER_REGEN_ENABLED")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("PLAYER_ENTER_COMBAT")
events:RegisterEvent("PLAYER_LEAVE_COMBAT")
-- 내 시전과 다른 파티·공격대원의 시전(다른 탱커 도발)을 함께 받는다. 유닛은 처리할 때 가린다.
events:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED")
events:SetScript("OnEvent", function(self, event, first, second, third)
    if event == "ADDON_LOADED" then
        if first == ADDON_NAME then
            InitDB()
            PlacePullFrame()
            CreateSettingsPage()
            self:UnregisterEvent("ADDON_LOADED")
            -- 오류와 평타 신호는 세는 곳(TankAlertDB)이 생긴 뒤에 받는다. 평타 신호는 포에버에만 있어서
            -- 다른 게임에서는 등록이 실패하므로 보호 안에서 한다.
            self:RegisterEvent("UI_ERROR_MESSAGE")
            local ok, registered = pcall(self.RegisterEvent, self, "PLAYER_SWING")
            swingWatched = ok and registered ~= false
        end
    elseif event == "UI_ERROR_MESSAGE" then
        OnErrorMessage(first, second)
    elseif event == "PLAYER_SWING" then
        CountRead("swing", first)
        swingAt = GetTime()
    elseif event == "PLAYER_LOGIN" then
        LoadTauntNames()
        LoadDrinkName()
        C_Timer.NewTicker(SCAN_SECONDS, Scan)
    elseif event == "PLAYER_ENTER_COMBAT" then
        attacking = true
    elseif event == "PLAYER_LEAVE_COMBAT" then
        attacking = false
    elseif event == "PLAYER_TARGET_CHANGED" then
        targetWarned, tauntDeadline, facingErrorAt, heldTarget, offtankWarned = false, nil, nil, false, false
        myThreatWarned = false
    elseif event == "PLAYER_REGEN_ENABLED" then
        targetWarned, facingErrorAt, heldTarget = false, nil, false
    elseif event == "GROUP_ROSTER_UPDATE" then
        -- 토큰이 가리키는 사람이 바뀔 수 있어서 기다리던 다른 사람의 도발도 버린다.
        wipe(aggroLevels)
        wipe(otherTaunts)
    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        if first == "player" then
            OnSpellSucceeded(third)
        else
            OnGroupSpellSucceeded(first, third)
        end
    end
end)
