-- Loot Ledger · 주사위: 그룹원이 /주사위(/roll)로 굴린 결과를 한 판씩 모아, 득 수와 규칙에 따라
-- 승자를 보여 준다.
-- 결과 줄은 시스템 채팅(CHAT_MSG_SYSTEM)으로 오고, 게임의 문구(RANDOM_ROLL_RESULT)로 패턴을 만들어
-- 읽는다(전리품 줄과 같은 방식이라 한국어·영어 클라이언트 모두 된다). 숨김 값으로 오는 줄은 건드리지 않는다.
-- 판: 마지막 굴림 뒤 30초(첫 굴림 전에는 60초)가 지나거나, 굴리는 중에 그룹 채팅에 다른 템 링크가 올라오면
-- 다음 굴림은 새 판이다. 내 그룹 채팅 줄에 템 링크와 판 종류 말(주특·부특·전원)이 함께 있으면 그 판이 바로
-- 열린다(OnGroupChat). 판이 시작되기 직전(또는 직후) 그룹 채팅에 올라온 템 링크를 그 판의 템으로 본다.
-- 한 사람은 첫 굴림만 센다(다시 굴리면 표시만 한다). 1-100이 아닌 굴림, 기록에 없는 사람, 그룹을
-- 나간 사람은 승자에서 뺀다. 동점이면 "새 판"으로 다시 굴리게 한다.
-- LootCount.lua가 ns로 내보낸 함수를 쓴다(그 파일 끝의 내보내기 참고).
local _, ns = ...
local L = ns.L

local ROUND_IDLE_SECONDS = 30
local ITEM_LINK_SECONDS = 60          -- 판이 시작되기 전 이 시간 안에 올라온 템 링크를 그 판의 템으로 본다
local LATE_ITEM_SECONDS = 15          -- 첫 굴림 뒤 이 시간 안에 올라온 템 링크도 그 판의 템으로 본다
local ROLL_WIDTH = 320
local ROLL_HEADER = 50
local ROLL_ROW = 20
local ROLL_FOOTER = 58
-- 창에 보이는 줄 수: 5인 기록 5줄, 공격대 기록 12줄(2026-12-03). 넘치면 휠이나 오른쪽 스크롤 막대로 본다.
local PARTY_ROWS, RAID_ROWS = 5, 12
local TOP_LINES = 3                   -- 결과 공지에 한 줄씩 올리는 위 순위 수(40인 공격대에서도 짧게)
local DEFAULT_POSITION = { point = "TOP", relPoint = "TOP", x = 0, y = -160 }
local MODES = { "need", "nogain", "high", "low" }
-- 판 종류(2026-12-03 공격대 지원): 주특(main)과 부특(off). 2026-12-06부터 전원(all)도 있다(부른 대로 셈,
-- docs/LootCount/plans/2026-12-06-count-by-call-design.md). 템 링크가 올라온 내 그룹 채팅 줄에서 마지막에 나온
-- 말을 따른다(템 이름 속 말은 보지 않는다). 설계: docs/LootCount/plans/2026-12-03-raid-support-design.md
local OFF_WORDS = { "부특", "off spec", "offspec", "off-spec" }
local MAIN_WORDS = { "주특", "main spec", "mainspec", "main-spec" }
local ALL_WORDS = { "전원", "everyone" }   -- "모두"는 넣지 않는다: "주특 있는 분 모두 굴려 주세요"가 전원 판이 된다
local KIND_WORDS = { { "main", MAIN_WORDS }, { "off", OFF_WORDS }, { "all", ALL_WORDS } }
local NEXT_KIND = { main = "off", off = "all", all = "main" }   -- 종류 버튼을 누를 때마다
local CALL_MENU_ROWS = 20             -- [부르기] 메뉴가 이보다 길면 스크롤한다(포에버 애드온 여럿이 SetScrollMode를 쓴다)
local HELD_COLOR = "|cffff9f40"       -- 보관 꼬리표 색(LootCount.lua view.MARKS와 같다)
local OFF_COLOR = "|cffc080ff"         -- 부특 색(같은 표)
local ALL_COLOR = "|cff7fd4ff"         -- 전원 색(종류 버튼)
local GROUP_CHAT = {
    "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER",
    "CHAT_MSG_RAID_WARNING", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER",
}

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    ROLL_TITLE = "Rolls",
    ROLL_NO_ITEM = "No item linked",
    ROLL_MODE_need = "Fewest items first",
    ROLL_MODE_nogain = "No-loot players only",
    ROLL_MODE_high = "Highest roll",
    ROLL_MODE_low = "Lowest roll",
    ROLL_MODE_TIP = "Winner rule",
    ROLL_MODE_TIP_LINE = "Applies to this round only.",
    ROLL_COUNT = "%d won",
    ROLL_COUNT_ZERO = "No loot",
    ROLL_FLAG_NOT_MEMBER = "not in record",
    ROLL_FLAG_ABSENT = "left group",
    ROLL_FLAG_RANGE = "rolled %d-%d",
    ROLL_FLAG_HAS_LOOT = "has loot",
    ROLL_FLAG_REROLL = "rolled again",
    ROLL_STATUS_ROLLING = "Rolling · last roll %ds ago",
    ROLL_STATUS_WAITING = "Waiting for rolls",
    ROLL_STATUS_DONE = "Round finished",
    ROLL_STATUS_WINNER = "Winner: %s",
    ROLL_STATUS_TIE = "Tie: please roll again",
    ROLL_STATUS_ALL_OUT = "All tied out: roll again",
    ROLL_STATUS_OUT_N = "%d tied out",
    ROLL_STATUS_NONE = "No eligible roll yet",
    ROLL_EMPTY = "No rolls yet.\nRolls show up here when someone uses /roll.",
    ROLL_ANNOUNCE = "Announce",
    ROLL_ANNOUNCE_TIP = "Posts the item and rule, then the top three",
    ROLL_ANNOUNCE_TIP2 = "one line each, to party or raid chat.",
    ROLL_NEW_ROUND = "New round",
    ROLL_NEW_ROUND_TIP = "Start over with the same item, e.g. after a tie.",
    ROLL_NEW_ROUND_TIP2 = "After a round with no winner, only the tied players' rolls count.",
    ROLL_CLOSE = "Close",
    ROLL_LINE_RANK = "%d. %s %d",
    ROLL_KIND_main = "Main",
    ROLL_KIND_off = "Off",
    ROLL_KIND_all = "All",
    ROLL_KIND_none = "None",
    ROLL_HEAD_main = "Main spec",
    ROLL_HEAD_off = "Off spec",
    ROLL_HEAD_all = "Everyone",
    ROLL_KIND_TIP = "Round kind",
    ROLL_KIND_TIP_LINE = "Click to switch this round: main, off, everyone.",
    ROLL_KIND_TIP_LINE2 = "Your record of the item is counted by this kind too.",
    ROLL_KIND_TIP_LINE3 = "\"None\": no kind called yet (click for main).",
    ROLL_KIND_TIP_LINE4 = "Items you hand out from such a round are not counted.",
    ROLL_CALL = "Call",
    ROLL_CALL_TIP = "Call an item",
    ROLL_CALL_TIP_LINE = "Pick one of your items in this record and call a roll",
    ROLL_CALL_TIP_LINE2 = "for main spec, off spec or everyone. Held items come first.",
    ROLL_CALL_MENU = "Items to call",
    ROLL_CALL_NONE = "You have no items in this record.",
    ROLL_CALL_MAIN = "Call for main spec",
    ROLL_CALL_OFF = "Call for off spec",
    ROLL_CALL_ALL = "Call for everyone",
    ROLL_CALL_HELD = "held",
    ROLL_ITEM_MENU = "Change this round's item",
    ROLL_ITEM_MINE = "Your items in this record",
    ROLL_ITEM_RECENT = "Recently linked",
    ROLL_ITEM_NONE = "No items to pick.",
    ROLL_ITEM_TIP = "Click: change the item · Shift-click: link in chat",
    ROLL_ITEM_LOCKED = "Can't change: the round moved on, was announced, or the item went out.",
    ROLL_TIED_OUT = "Tied out",
    ROLL_FLAG_TIED_OUT = "tied out",
    ROLL_FLAG_NOT_TIED = "not in the tie",
    ROLL_STATUS_ONLY = "tied players only",
    ROLL_LOCKED = "Another item came up after this round, so it can't be changed.",
    ROLL_TIE_OUT = "Ties are out (tied players drop)",
    ROLL_LINE_ALL_OUT = "All tied out: %s · please roll again",
    SETTINGS_ROLL_TIE_OUT = "Ties are out (off: roll again)",
    ROLL_LINE_TIE = "Tie: %s · please roll again",
    ROLL_NO_RESULT = "No winner to announce yet.",
    ROLL_IN_COMBAT = "Announce after combat.",
    ROLL_REAL_READ = "Real roll line read: %s %d (%d-%d)",
    ROLL_TEST_RESULT = "Roll lines: %d of %d read",
    ROLL_TEST_NO_FORMAT = "This client has no roll text to test with.",
    ROLL_POSITION_RESET = "Moved the roll window back to its first spot.",
    HELP_ROLLS = "Open the roll window",
    SETTINGS_ROLL_NAME = "Rolls",
    SETTINGS_ROLL_ABOUT = "Collects your group's /roll results into rounds\nand shows the winner by your loot rule.",
    SETTINGS_ROLL_POPUP = "Show the roll window when a round starts",
    SETTINGS_ROLL_RULE = "Default winner rule",
    SETTINGS_ROLL_NOTES = "A new round starts after 30 seconds without rolls (60 before the first roll),\n"
        .. "or when another item is linked in group chat during the rolls.\n"
        .. "Only a player's first roll counts.\n"
        .. "Ties out: if two or more tie for first, they all drop\n"
        .. "and the next highest wins.",
    SETTINGS_ROLL_OPEN = "Open roll window",
    SETTINGS_ROLL_RESET = "Reset window position",
    SETTINGS_RAID_NAME = "Raid",
    SETTINGS_RAID_ABOUT = "Settings for 10, 20 and 40-player raids that hand out loot\n"
        .. "by main spec, fewest items first. Holding and the count grade apply\n"
        .. "to raid records only; the off-spec settings apply to every record.",
    SETTINGS_RAID_HOLD = "Hold items I loot as master looter until they are handed out",
    SETTINGS_RAID_HOLD_NOTE = "Held items are not counted. Trading one away makes it the receiver's and winning\n"
        .. "its roll makes it yours; it then counts by its call (a main spec call counts as a win).",
    SETTINGS_RAID_GRADE = "Lowest quality that counts in raid records (items you didn't hand out)",
    SETTINGS_RAID_GRADE_2 = "Uncommon+",
    SETTINGS_RAID_GRADE_3 = "Rare+",
    SETTINGS_RAID_GRADE_4 = "Epic+",
    SETTINGS_RAID_GRADE_NOTE = "Applies to loot someone else hands out: lower items stay in the record but are not counted.\n"
        .. "Items you hand out count by their call, whatever their quality.",
    SETTINGS_RAID_OFF_RULE = "Off-spec round winner rule",
    SETTINGS_RAID_OFF_COUNTS = "Count off-spec items as a win",
    SETTINGS_RAID_NOTES = "Switch the round kind with [Main]/[Off]/[All] in the roll window. A round opens right away\n"
        .. "when your own group chat line links an item and says \"main spec\", \"off spec\" or \"everyone\".\n"
        .. "Items you hand out count by their call (main spec: a win; everyone or no call: not counted).\n"
        .. "If one is wrong, click its icon in the main window to switch it.",
}
local KO = {
    ROLL_TITLE = "주사위",
    ROLL_NO_ITEM = "템 링크 없음",
    ROLL_MODE_need = "저득 우선",
    ROLL_MODE_nogain = "무득자만",
    ROLL_MODE_high = "높은 수",
    ROLL_MODE_low = "낮은 수",
    ROLL_MODE_TIP = "승자 규칙",
    ROLL_MODE_TIP_LINE = "이번 판에만 적용됩니다.",
    ROLL_COUNT = "%d득",
    ROLL_COUNT_ZERO = "무득",
    ROLL_FLAG_NOT_MEMBER = "기록에 없음",
    ROLL_FLAG_ABSENT = "그룹 나감",
    ROLL_FLAG_RANGE = "%d-%d 굴림",
    ROLL_FLAG_HAS_LOOT = "득 있음",
    ROLL_FLAG_REROLL = "다시 굴림",
    ROLL_STATUS_ROLLING = "굴리는 중 · %d초 전 굴림",
    ROLL_STATUS_WAITING = "굴림 기다리는 중",
    ROLL_STATUS_DONE = "이번 판 끝",
    ROLL_STATUS_WINNER = "승자: %s",
    ROLL_STATUS_TIE = "동점: 다시 굴려 주세요",
    ROLL_STATUS_ALL_OUT = "모두 동수 탈락: 다시 굴리기",
    ROLL_STATUS_OUT_N = "동수 탈락 %d명",
    ROLL_STATUS_NONE = "아직 승자가 될 굴림이 없습니다",
    ROLL_EMPTY = "아직 굴림이 없습니다.\n누가 /주사위를 굴리면 여기에 나옵니다.",
    ROLL_ANNOUNCE = "결과 공지",
    ROLL_ANNOUNCE_TIP = "템과 규칙 한 줄, 그다음 위 세 명을 한 줄씩",
    ROLL_ANNOUNCE_TIP2 = "파티·공격대 채팅에 올립니다.",
    ROLL_NEW_ROUND = "새 판",
    ROLL_NEW_ROUND_TIP = "같은 템으로 다시 굴립니다(동점일 때 등).",
    ROLL_NEW_ROUND_TIP2 = "승자 없이 끝난 판이면 동점자의 굴림만 받습니다.",
    ROLL_CLOSE = "닫기",
    ROLL_LINE_RANK = "%d. %s %d",
    ROLL_KIND_main = "주특",
    ROLL_KIND_off = "부특",
    ROLL_KIND_all = "전원",
    ROLL_KIND_none = "없음",
    ROLL_HEAD_main = "주특",
    ROLL_HEAD_off = "부특",
    ROLL_HEAD_all = "전원",
    ROLL_KIND_TIP = "판 종류",
    ROLL_KIND_TIP_LINE = "누를 때마다 주특, 부특, 전원 차례로 이번 판의 종류를 바꿉니다.",
    ROLL_KIND_TIP_LINE2 = "그 템 기록의 득도 이 종류대로 셉니다.",
    ROLL_KIND_TIP_LINE3 = "'없음'은 종류를 정해 부르지 않은 판입니다(누르면 주특).",
    ROLL_KIND_TIP_LINE4 = "이런 판에서 내가 나눈 템은 득으로 안 셉니다.",
    ROLL_CALL = "부르기",
    ROLL_CALL_TIP = "템 부르기",
    ROLL_CALL_TIP_LINE = "이 기록에서 내 몫인 템을 골라 주특·부특·전원으로",
    ROLL_CALL_TIP_LINE2 = "부르고 새 판을 시작합니다. 보관인 템이 먼저 나옵니다.",
    ROLL_CALL_MENU = "부를 템",
    ROLL_CALL_NONE = "이 기록에 내 몫인 템이 없습니다.",
    ROLL_CALL_MAIN = "주특으로 부르기",
    ROLL_CALL_OFF = "부특으로 부르기",
    ROLL_CALL_ALL = "전원으로 부르기",
    ROLL_CALL_HELD = "보관",
    ROLL_ITEM_MENU = "판의 템 바꾸기",
    ROLL_ITEM_MINE = "내 몫 (이 기록)",
    ROLL_ITEM_RECENT = "최근 링크",
    ROLL_ITEM_NONE = "고를 템이 없습니다.",
    ROLL_ITEM_TIP = "누르면 템 바꾸기 · Shift+클릭: 채팅에 링크",
    ROLL_ITEM_LOCKED = "지난 판, 공지한 판, 넘긴 템은 바꿀 수 없습니다.",
    ROLL_TIED_OUT = "동수 탈락",
    ROLL_FLAG_TIED_OUT = "동수 탈락",
    ROLL_FLAG_NOT_TIED = "동수자 아님",
    ROLL_STATUS_ONLY = "동수자만",
    ROLL_LOCKED = "다른 템으로 넘어간 판이라 바꿀 수 없습니다.",
    ROLL_TIE_OUT = "동수 탈락 (동점이면 모두 탈락)",
    ROLL_LINE_ALL_OUT = "모두 동수 탈락: %s · 다시 굴려 주세요",
    SETTINGS_ROLL_TIE_OUT = "동점이면 동수 탈락 (끄면 다시 굴리기)",
    ROLL_LINE_TIE = "동점: %s · 다시 굴려 주세요",
    ROLL_NO_RESULT = "아직 공지할 승자가 없습니다.",
    ROLL_IN_COMBAT = "전투가 끝난 뒤에 공지해 주세요.",
    ROLL_REAL_READ = "실제 주사위 줄도 읽었습니다: %s %d (%d-%d)",
    ROLL_TEST_RESULT = "주사위 줄 읽기: %d개 중 %d개",
    ROLL_TEST_NO_FORMAT = "이 클라이언트에는 시험할 주사위 문구가 없습니다.",
    ROLL_POSITION_RESET = "주사위 창을 처음 자리로 옮겼습니다.",
    HELP_ROLLS = "주사위 창 열기",
    SETTINGS_ROLL_NAME = "주사위",
    SETTINGS_ROLL_ABOUT = "그룹원이 /주사위로 굴린 결과를 한 판씩 모아\n규칙에 따라 승자를 보여 줍니다.",
    SETTINGS_ROLL_POPUP = "주사위가 시작되면 주사위 창 보이기",
    SETTINGS_ROLL_RULE = "기본 승자 규칙",
    SETTINGS_ROLL_NOTES = "마지막 굴림 뒤 30초(첫 굴림 전에는 60초)가 지나거나, 굴리는 중에\n"
        .. "그룹 채팅에 다른 템 링크가 올라오면 다음 굴림은 새 판입니다.\n"
        .. "한 사람은 첫 굴림만 셉니다.\n"
        .. "동수 탈락: 1위가 둘 이상이면 모두 빠지고\n"
        .. "다음 순위가 이깁니다.",
    SETTINGS_ROLL_OPEN = "주사위 창 열기",
    SETTINGS_ROLL_RESET = "창 위치 처음으로",
    SETTINGS_RAID_NAME = "공격대",
    SETTINGS_RAID_ABOUT = "10·20·40인 공격대에서 주특 저득주로 나눌 때 쓰는 설정입니다.\n"
        .. "보관과 득 등급은 공격대 기록에만, 부특 설정은 5인 기록에도 적용됩니다.",
    SETTINGS_RAID_HOLD = "전리품 담당자로 먹은 템은 나눌 때까지 득에서 빼기 (보관)",
    SETTINGS_RAID_HOLD_NOTE = "거래로 넘기면 받은 사람 몫, 내가 그 템 주사위에서 이기면 내 몫이 되고,\n"
        .. "득은 부른 판대로 셉니다(주특으로 부른 템은 1득).",
    SETTINGS_RAID_GRADE = "공격대 기록에서 득으로 셀 등급 (내가 나누지 않은 템)",
    SETTINGS_RAID_GRADE_2 = "고급(초록) 이상",
    SETTINGS_RAID_GRADE_3 = "희귀(파랑) 이상",
    SETTINGS_RAID_GRADE_4 = "영웅(보라) 이상",
    SETTINGS_RAID_GRADE_NOTE = "다른 사람이 나눈 템에 씁니다. 그보다 낮은 템은 기록에는 남고 득에서 빠집니다.\n"
        .. "내가 나눈 템은 등급과 상관없이 부른 판대로 셉니다.",
    SETTINGS_RAID_OFF_RULE = "부특 판 승자 규칙",
    SETTINGS_RAID_OFF_COUNTS = "부특으로 받은 템도 1득으로 세기",
    SETTINGS_RAID_NOTES = "판 종류는 주사위 창의 [주특]/[부특]/[전원]으로 바꿉니다.\n"
        .. "내 그룹 채팅 줄에 템 링크와 '주특'·'부특'·'전원'이 함께 있으면 그 판이 바로 열립니다.\n"
        .. "내가 나눈 템은 부른 판대로 셉니다(주특은 1득, 전원과 부르지 않은 템은 0득).\n"
        .. "틀리면 본 창에서 템 아이콘을 눌러 1득·0득을 바꿉니다.",
}
-- ROLL_TEST_RESULT는 두 언어 모두 (읽은 수, 만든 수) 순서다. 한국어 문장은 "%d개 중 %d개"라서
-- 만든 수가 먼저 읽히도록 값을 바꿔 넣는다(아래 /득 테스트).
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local round                           -- 지금 판
-- 지난 판(2026-12-06): 새것부터 PAST_ROUNDS개. 넘기기 전에 다음 템을 불러도 AddLoot가 그 템의 판을 찾는다
-- (ns.RoundFor, 마지막 굴림 뒤 PAST_ROUND_SECONDS초까지).
local pastRounds = {}
local PAST_ROUNDS, PAST_ROUND_SECONDS = 20, 300
local lastItem                        -- { link, at, kind, sent } 그룹 채팅에 마지막으로 올라온 템 링크(OnGroupChat)
local recentLinks = {}                -- 그룹 채팅에 올라온 템 링크(새것부터, 템 바꾸기 메뉴, RememberLink)
local RECENT_LINKS = 8
local rollPattern                     -- RANDOM_ROLL_RESULT로 만든 패턴(없으면 false)
local frame
local rows = {}
local ui = {}
local scroll = 0                      -- 창의 줄 목록을 몇 줄 내려 보는지(새 판이면 0)
local RefreshRolls = function() end

local function ParseRoll(text)
    if rollPattern == nil then
        rollPattern = ns.MakePattern(RANDOM_ROLL_RESULT) or false
    end
    if not rollPattern then
        return nil
    end
    local args = ns.Match(rollPattern, text)
    if not args or type(args[1]) ~= "string" then
        return nil
    end
    local roll, low, high = tonumber(args[2]), tonumber(args[3]), tonumber(args[4])
    if not (roll and low and high) then
        return nil
    end
    return args[1], roll, low, high
end

local function ItemIDOf(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- 말 목록 가운데 하나가 글에 마지막으로 나온 자리(바이트). 없으면 0.
local function LastAt(text, words)
    local best = 0
    for _, word in ipairs(words) do
        local from = 1
        while true do
            local at = text:find(word, from, true)
            if not at then
                break
            end
            best = math.max(best, at)
            from = at + 1
        end
    end
    return best
end

-- 판 종류 말: 템 링크를 뺀 줄에서 "주특", "부특", "전원"(영어 main spec, off spec, everyone) 가운데 마지막에
-- 나온 말. 없으면 nil. 모의 시험: tests/LootCount/test_raid_rolls.py (round_kind)
local function RoundKind(text)
    local plain = text:gsub("|H.-|h.-|h", ""):lower()
    local best, kind = 0, nil
    for _, pair in ipairs(KIND_WORDS) do
        local at = LastAt(plain, pair[2])
        if at > best then
            best, kind = at, pair[1]
        end
    end
    return kind
end

-- 판 종류의 기본 승자 규칙: 주특은 기본 승자 규칙(기본 저득 우선), 부특은 부특 판 규칙(기본 높은 수),
-- 전원은 늘 높은 수(2026-12-06). 모의 시험: tests/LootCount/test_raid_rolls.py (mode_for)
local function ModeFor(kind)
    if kind == "all" then
        return "high"
    end
    local db = ns.GetDB()
    if kind == "off" then
        return db.offspecMode or "high"
    end
    return db.rollMode or "need"
end

-- 보이는 줄 수: 공격대 기록이면 12줄, 그 밖은 5줄. 테스트 중이면 테스트 기록을 본다.
local function MaxRows()
    local raid = ns.IsRaidRecord and ns.IsRaidRecord(ns.GetTestSession() ~= nil)
    return raid and RAID_ROWS or PARTY_ROWS
end

-- 결과 공지 첫 줄: "[템] · 주특 · 저득 우선". 누가 가져가는지는 다음 줄의 1위가 보여 준다. 부르지 않은 판(kind nil)은
-- 종류를 쓰지 않는다(코드 검토 뒤 2026-12-06: 득으로 안 세는 판을 "주특"으로 알리지 않게).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (announce_head)
local function AnnounceHead(item, kind, mode)
    local head = L["ROLL_MODE_" .. mode]
    if kind then
        head = L["ROLL_HEAD_" .. kind] .. " · " .. head
    end
    if item then
        head = item .. " · " .. head
    end
    return head
end

-- 마지막 굴림 뒤 판이 끝나는 시간(AddRoll이 새 판을 여는 때, 창의 상태 줄). 아직 아무도 굴리지 않은 판([부르기],
-- 전리품 나누기, 채팅으로 연 판, [새 판])은 ITEM_LINK_SECONDS초까지 기다린다(2026-12-06: 돌아온 부르는 글에서는
-- 종류를 읽지 않으니, 늦게 굴려도 부른 판을 잃지 않게). 모의 시험: test_raid_rolls.py (round_idle)
local function IdleSeconds(r)
    return #r.rolls > 0 and ROUND_IDLE_SECONDS or ITEM_LINK_SECONDS
end

-- 판의 굴림을 규칙대로 세운다. 돌려주는 값: 줄 목록, 승자(없으면 nil), 다시 굴려야 할 동점자 목록
-- (동수 탈락을 끈 때), 동수 탈락으로 빠진 굴림 목록.
local function Rank()
    local db = ns.GetDB()
    local session = ns.GetTestSession() or db.session
    local info = {}
    if session then
        for _, entry in ipairs(ns.BuildRows(session)) do
            info[entry.key] = entry
        end
    end
    local mode = round.mode
    local list = {}
    for _, roll in ipairs(round.rolls) do
        local entry = info[roll.key]
        roll.entry = entry
        roll.count = entry and entry.count or nil
        roll.badRange = roll.low ~= 1 or roll.high ~= 100
        roll.hasLoot = mode == "nogain" and entry ~= nil and entry.count > 0
        -- 재주사위는 동수자만(2026-12-06): [새 판]이 받는 사람(round.only)이 아니면 승자에서 뺀다.
        -- 모의 시험: tests/LootCount/test_rolls_rules.py (rank, only)
        roll.notTied = (round.only ~= nil and not round.only[roll.key]) or nil
        roll.eligible = entry ~= nil and entry.present and not roll.badRange and not roll.hasLoot and not roll.notTied
        roll.tiedOut = nil
        table.insert(list, roll)
    end
    table.sort(list, function(a, b)
        if a.eligible ~= b.eligible then
            return a.eligible
        end
        if mode == "need" and a.eligible and a.count ~= b.count then
            return a.count < b.count
        end
        if a.roll ~= b.roll then
            if mode == "low" then
                return a.roll < b.roll        -- 낮은 수: 작은 수가 이긴다
            end
            return a.roll > b.roll
        end
        return a.at < b.at
    end)
    -- 위에서부터 같은 수(저득 우선이면 득 수까지 같은) 무리를 본다. 혼자면 그 사람이 승자다.
    -- 둘 이상이면 동수 탈락(동탈): 모두 빼고 다음 무리로 간다. 동수 탈락을 끈 판이면 다시 굴릴 동점이다.
    -- 모두 빠지면 승자가 없다(다시 굴린다).
    local out = {}
    local index = 1
    while list[index] and list[index].eligible do
        local first = list[index]
        local group = { first }
        local nextIndex = index + 1
        while list[nextIndex] and list[nextIndex].eligible and list[nextIndex].roll == first.roll
            and (mode ~= "need" or list[nextIndex].count == first.count) do
            table.insert(group, list[nextIndex])
            nextIndex = nextIndex + 1
        end
        if #group == 1 then
            return list, first, nil, out
        end
        if not round.tieOut then
            return list, nil, group, out
        end
        for _, roll in ipairs(group) do
            roll.tiedOut = true
            table.insert(out, roll)
        end
        index = nextIndex
    end
    return list, nil, nil, out
end

local function DisplayName(roll)
    return roll.entry and roll.entry.member.name or roll.name
end

-- 굴림 옆에 붙이는 사유(창의 줄과 공지의 "제외"에 같이 쓴다). withReroll: "다시 굴림"도 붙인다.
local function Flags(roll, withReroll)
    local flags = {}
    if not roll.entry then
        table.insert(flags, L.ROLL_FLAG_NOT_MEMBER)
    elseif not roll.entry.present then
        table.insert(flags, L.ROLL_FLAG_ABSENT)
    end
    if roll.badRange then
        table.insert(flags, L.ROLL_FLAG_RANGE:format(roll.low, roll.high))
    end
    if roll.hasLoot then
        table.insert(flags, L.ROLL_FLAG_HAS_LOOT)
    end
    if roll.tiedOut then
        table.insert(flags, L.ROLL_FLAG_TIED_OUT)
    end
    if roll.notTied then
        table.insert(flags, L.ROLL_FLAG_NOT_TIED)
    end
    if withReroll and roll.extra then
        table.insert(flags, L.ROLL_FLAG_REROLL)
    end
    return flags
end

-- 공지의 결과 다음 줄들: 규칙대로 세운 순서에서 위 세 명(TOP_LINES)을 한 줄씩 lines에 더한다
-- ("1. 만두 87 (무득)"). 득 수는 저득 우선일 때만 붙인다. 동수 탈락으로 빠진 사람은 순위에 넣지 않고
-- (승자가 있는 판이면 Announce가 따로 한 줄로 쓴다), 승자에서 뺀 굴림은 올리지 않는다. 이름은 짧은
-- 이름(첫 낱말)이다. 2026-11-23 전에는 모든 굴림을 이어 붙였는데, 40인 공격대에서는 너무 길어진다.
local function AddTopLines(list, lines)
    local rank = 0
    for _, roll in ipairs(list) do
        if rank >= TOP_LINES or not roll.eligible then
            break                             -- 승자가 될 수 있는 굴림이 앞에 놓인다(Rank)
        end
        if not roll.tiedOut then
            rank = rank + 1
            local text = L.ROLL_LINE_RANK:format(rank, roll.key, roll.roll)
            if round.mode == "need" then
                local count = roll.count or 0
                text = text .. " (" .. (count == 0 and L.ROLL_COUNT_ZERO or L.ROLL_COUNT:format(count)) .. ")"
            end
            table.insert(lines, text)
        end
    end
end

-- 판의 출처(코드 검토 뒤, 2026-12-03): round.record는 [부르기]로 고른 그 기록, round.source는 "pick"([부르기]),
-- "corpse"(전리품 나누기: 템이 시체에 있다), nil(채팅으로 시작). 같은 템을 둘 들고 있어도 표시가 엉뚱한 기록에
-- 붙지 않게, 고른 판은 그 기록만 고치고, 시체 판은 받을 때 AddLoot가 정하게 두고, 채팅 판만 MarkTarget으로 고른다.
-- 같은 템의 새 판은 출처와 기록을 이어 받는다(CarryFrom, 2026-12-06).

-- 지난 판 마무리(공장 보관): 승자가 나고 템을 아는 판이면 한 번만(resolved) 내 보관을 풀어 내 득으로 센다.
-- [결과 공지] 때와 새 판으로 넘어갈 때 부른다. 모의 시험: tests/LootCount/test_raid_rolls.py (finish_round)
local function FinishRound()
    if not (round and round.item) or round.resolved or not ns.MyKey then
        return
    end
    local _, winner = Rank()
    if not (winner and winner.key == ns.MyKey()) then
        return
    end
    round.resolved = true
    if round.record then
        if round.record.held then
            round.record.held = nil
            if ns.Refresh then
                ns.Refresh()
            end
        end
    elseif round.source ~= "corpse" and ns.ResolveHeld then
        ns.ResolveHeld(round.item, round.test)
    end
end

-- kind: "main"(주특, 기본), "off"(부특), "all"(전원). mode를 주지 않으면 그 종류의 기본 승자 규칙이다.
-- from: { record, source, test, explicit, records, only } 판의 출처(위). test를 주지 않으면 테스트 중인지로 정한다.
-- explicit는 종류를 정해 부른 판인지다(2026-12-06: 부른 판만 기록에 붙는다). records는 그 판 동안 기록된 템이다
-- (AddLoot가 더한다. 넘긴 뒤 판 종류를 바꿔도 받은 사람 기록이 따라간다). only는 받는 사람(재주사위는 동수자만).
-- 바뀌는 판은 승자를 정해 두고(winnerKey) 지난 판(pastRounds)으로 남긴다. 승자는 마무리 전에 정한다(코드 검토 뒤:
-- 마무리가 내 보관을 풀면 득 수가 바뀌어 저득 우선·무득자만 판의 승자가 달라질 수 있다).
local function NewRound(item, mode, tieOut, kind, from)
    if round then
        local _, winner = Rank()
        round.winnerKey = winner and winner.key or nil
    end
    FinishRound()
    if round then
        table.insert(pastRounds, 1, round)
        pastRounds[PAST_ROUNDS + 1] = nil
    end
    if tieOut == nil then
        tieOut = ns.GetDB().rollTieOut ~= false
    end
    kind = kind or "main"
    from = from or {}
    local test = from.test
    if test == nil then
        test = ns.GetTestSession() ~= nil
    end
    scroll = 0
    round = {
        started = GetTime(), last = GetTime(), rolls = {}, byKey = {},
        item = item, kind = kind, mode = mode or ModeFor(kind), tieOut = tieOut,
        record = from.record, source = from.source, test = test,
        explicit = from.explicit == true, records = from.records or {}, only = from.only,
        marked = from.marked, markedBefore = from.markedBefore, markedCall = from.markedCall,
    }
end

-- 판의 기록에 부른 판을 붙인다(2026-12-06): 고른 판은 그 기록, 채팅 판은 처음 붙인 내 기록(없으면 MarkCall이
-- 보관 먼저 골라 주고, 판이 기억한다), 시체 판은 그 판 동안 기록된 템(records). 아직 받지 않은 시체 템은 받을 때
-- AddLoot가 붙인다. 모의 시험: tests/LootCount/test_raid_rolls.py (set_kind_call)
-- 이 판이 부른 판을 처음 붙인 기록과 그 전 값(view.CallState)을 적어 둔다(2026-12-07 코드 검토 뒤). 판의 템을
-- 바꾸면(ChangeItem) 이 기록만 그 값으로 되살린다. 앞 판이 붙인 부른 판을 이어 받은 기록(CarryFrom)은 이 판이 다시
-- 붙이기 전까지 적지 않는다. call은 이 판이 그 기록에 마지막으로 붙인 종류다(markedCall: 그 뒤 손으로 바꿨는지
-- 볼 때 쓴다, 두 번째 검토 뒤). 모의 시험: tests/LootCount/test_raid_rolls.py (note_mark)
local function NoteMark(record, before, call)
    if record and before and round.marked ~= record then
        round.marked, round.markedBefore = record, before
    end
    if record and round.marked == record then
        round.markedCall = call
    end
end

local function MarkRound()
    if not round.record and round.source ~= "corpse" and round.item and ns.MarkCall then
        local record, before = ns.MarkCall(round.item, round.kind, round.test)
        round.record = record
        NoteMark(record, before, round.kind)
    elseif round.record and ns.SetCall then
        NoteMark(round.record, ns.SetCall(round.record, round.kind), round.kind)
    end
    for _, record in ipairs(round.records) do
        if record ~= round.record and ns.SetCall then
            ns.SetCall(record, round.kind)
        end
    end
end

-- 지금 판의 종류를 바꾸고 종류를 정해 부른 판으로 둔다(내 채팅 줄의 종류 말, 종류 버튼). 그 판의 기록도 따라간다.
local function SetKind(kind)
    round.kind, round.mode, round.explicit = kind, ModeFor(kind), true
    MarkRound()
end

-- 같은 템인지: 링크 글자가 아니라 템 아이디로(다른 사람이 올린 링크는 레벨 칸 등이 다를 수 있다).
local function SameItem(a, b)
    local id = ItemIDOf(a)
    return id ~= nil and id == ItemIDOf(b)
end

-- 그룹 채팅에 올라온 템 링크를 템 바꾸기 메뉴에 남긴다(2026-12-07). 같은 템(아이디)은 하나만, 새것부터 8개.
-- 모의 시험: tests/LootCount/test_raid_rolls.py (remember_link)
local function RememberLink(link)
    for index = #recentLinks, 1, -1 do
        if SameItem(recentLinks[index], link) then
            table.remove(recentLinks, index)
        end
    end
    table.insert(recentLinks, 1, link)
    recentLinks[RECENT_LINKS + 1] = nil
end

-- 판의 템이 이미 누군가에게 갔는지(두 번째 코드 검토 뒤 2026-12-06): 그 판 동안 기록된 템(records, 시체에서
-- 나눔)이 있거나, 판의 내 기록(record)을 거래로 넘겼다(판 기록 sale, 다른 사람 몫).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (handed_out)
local function HandedOut(r)
    local record = r.record
    return #r.records > 0 or (record ~= nil and (record.sale ~= nil or record.owner ~= (ns.MyKey and ns.MyKey())))
end

-- 같은 템의 새 판(채팅으로 다시 부름, 늦은 굴림)이 지금 판에서 이어 받는 것을 from에 적는다(두 번째 코드 검토 뒤
-- 2026-12-06). 출처(source: 늦은 굴림이 연 시체 판의 새 판이 내 가방 템을 고치지 않게)와 판의 내 기록(record:
-- 다른 종류로 다시 부르면 MarkTarget은 이미 부른 템을 고르지 않는다). 기록은 아직 가지 않았고 승자가 없을 때만
-- 잇는다. 승자가 있어도 보관이 아닌 템(5인 기록 등)은 종류를 바꿔 다시 부른 것이라 잇는다(내가 이긴 판은 빼고).
-- 보관 템은 그 승자 몫이라 같은 템을 또 부르면 다음 템이다(MarkTarget이 아직 안 부른 보관 템을 고른다).
-- 판의 템이 이미 갔으면 출처도 잇지 않는다(세 번째 검토 뒤: 나눈 시체 판 뒤에 부른 가방 템이 시체 판이 되지 않게).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (carry_from)
local function CarryFrom(link, from)
    if not (round and SameItem(round.item, link) and (round.test == true) == (from.test == true))
        or HandedOut(round) then
        return from
    end
    from.source = round.source
    local record = round.record
    if record then
        local _, winner = Rank()
        if not winner or (winner.key ~= (ns.MyKey and ns.MyKey()) and not record.held) then
            from.record = record
            -- 승자 없는 판의 부른 판은 새 판이 이어 받는다(템을 바꾸면 처음 값으로 되살리게). 승자가 있으면 그 판의
            -- 것이라 잇지 않는다(코드 검토 뒤 2026-12-07: 늦은 굴림이 연 판의 템을 바꿔도 앞 판의 부른 판은 둔다).
            if not winner and round.marked == record then
                from.marked, from.markedBefore, from.markedCall = round.marked, round.markedBefore, round.markedCall
            end
        end
    end
    return from
end

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    ns.GetDB().rollPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    frame:SetUserPlaced(false)
end

local function PlaceFrame()
    local position = ns.GetDB().rollPosition or DEFAULT_POSITION
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

local function Announce()
    if not round then
        return
    end
    if InCombatLockdown() then
        ns.Say(L.ROLL_IN_COMBAT)
        return
    end
    -- 첫 줄은 템, 판 종류, 규칙만("[템] · 주특 · 저득 우선", 판 종류는 2026-12-03부터). 누가 가져가는지는
    -- 다음 줄의 1위가 보여 준다. 2026-11-23 사용자 요청: 예전 첫 줄("[주사위] [템] 만두 획득 (87, 0득)")은
    -- 다음 줄과 겹쳐 정보가 넘쳤다. 동점이면 첫 줄 끝에 다시 굴릴 사람을 쓴다. 그다음 위 세 명을 한 줄씩,
    -- 동수 탈락이 있었으면 한 줄 더.
    local list, winner, tied, out = Rank()
    local head = AnnounceHead(round.item, round.explicit and round.kind or nil, round.mode)
    local lines
    if winner then
        lines = { head }
    elseif tied or #out > 0 then
        local names = {}
        for _, roll in ipairs(tied or out) do
            table.insert(names, DisplayName(roll))
        end
        local text = tied and L.ROLL_LINE_TIE or L.ROLL_LINE_ALL_OUT
        lines = { head .. " · " .. text:format(table.concat(names, ", ")) }
    else
        ns.Say(L.ROLL_NO_RESULT)
        return
    end
    AddTopLines(list, lines)
    -- 모두 동수 탈락한 판은 첫 줄에 이미 이름이 있다.
    if winner and #out > 0 then
        local names = {}
        for _, roll in ipairs(out) do
            table.insert(names, roll.key .. " " .. roll.roll)
        end
        ns.PackGroup(L.ROLL_TIED_OUT .. ": ", names, ", ", lines)
    end
    ns.SendLines(lines, round.test)
    -- 승자를 알린 판: 그 뒤 같은 템·종류 줄은 같은 템 두 번째 부름이다(ChatCall, 두 번째 코드 검토 뒤).
    round.announced = winner ~= nil or round.announced
    FinishRound()                     -- 내가 이긴 판이면 그 템의 내 보관을 푼다
end

-- 지난 판(4-2): 굴리는 중에 다른 템이 올라와 닫혔거나(closed), 아무도 안 굴렸는데 내가 다른 템을 올렸다(locked).
-- 종류 버튼과 규칙 메뉴가 그 판을 바꾸지 않는다.
local function PastLocked()
    return round ~= nil and (round.closed or round.locked) == true
end

-- 종류 버튼: 주특 → 부특 → 전원 → 주특(2026-12-06, 전에는 [주특]/[부특] 둘). 그 판의 기록도 따라간다(SetKind).
-- 부르지 않은 판("없음")은 처음 누르면 주특이다(코드 검토 뒤).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (next_kind, toggle_kind)
local function ToggleKind()
    if not round or PastLocked() then
        return
    end
    SetKind(round.explicit and NEXT_KIND[round.kind] or "main")
    RefreshRolls()
end

-- [새 판]이 받을 사람(2026-12-06, 판 바로잡기 4-3): 승자 없이 끝난 판이면 동점자(동수 탈락을 끈 판) 또는 동수
-- 탈락한 사람 모두만. 아무도 굴리지 않았으면 지난 제한 그대로, 승자가 있으면 누구나(nil).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (rematch_only), test_rolls_rules.py (rank, only)
local function RematchOnly(winner, tied, out)
    if winner then
        return nil
    end
    local group = tied or (#out > 0 and out) or nil
    if not group then
        return round.only
    end
    local only = {}
    for _, roll in ipairs(group) do
        only[roll.key] = true
    end
    return only
end

-- 지난 판이면 종류·규칙 버튼 툴팁 끝에 "바꿀 수 없습니다"를 붙인다.
local function LockTip(button)
    button:HookScript("OnEnter", function()
        if PastLocked() then
            GameTooltip:AddLine(L.ROLL_LOCKED, 1, 0.5, 0.5)
            GameTooltip:Show()
        end
    end)
end

-- [부르기]로 고른 템: 공대 채팅에 부르는 글(MasterLoot.lua CallLine)을 올리고, 그 종류로 새 판을 시작하고,
-- 고른 기록에 부른 판을 붙인다(2026-12-06, 전에는 부특 표시).
local function CallItem(item, kind)
    if InCombatLockdown() then
        ns.Say(L.ROLL_IN_COMBAT)
        return
    end
    local test = ns.GetTestSession() ~= nil
    ns.SendLines({ ns.CallLine and ns.CallLine(item.link, kind, test) or item.link }, test)
    NewRound(item.link, nil, nil, kind, { record = item, source = "pick", test = test, explicit = true })
    if ns.SetCall then
        NoteMark(item, ns.SetCall(item, kind), kind)
    end
    RefreshRolls()
end

-- [부르기] 메뉴: 지금 기록에서 내 몫인 템(보관 먼저). 템에 마우스를 올리면 주특·부특·전원으로 부르기가 나온다.
local function OpenCallMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu and ns.MyItems) then
        return
    end
    local items = ns.MyItems(ns.GetTestSession() ~= nil)
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.ROLL_CALL_MENU)
        if #items == 0 then
            root:CreateTitle(L.ROLL_CALL_NONE)
            return
        end
        if #items > CALL_MENU_ROWS and root.SetScrollMode then
            root:SetScrollMode(CALL_MENU_ROWS * 20)
        end
        for _, item in ipairs(items) do
            local entry = root:CreateButton(item.link .. (item.held and ("  " .. HELD_COLOR .. L.ROLL_CALL_HELD .. "|r") or ""))
            entry:CreateButton(L.ROLL_CALL_MAIN, function()
                CallItem(item, "main")
            end)
            entry:CreateButton(L.ROLL_CALL_OFF, function()
                CallItem(item, "off")
            end)
            entry:CreateButton(L.ROLL_CALL_ALL, function()
                CallItem(item, "all")
            end)
        end
    end)
end

-- 판의 템 바꾸기(2026-12-07 사용자 질문 "아이템 변경도 없던데?", 설계: docs/LootCount/plans/2026-12-07-roll-item-change-design.md).
-- 바꿀 수 있는 판: 지금 판이 있고, 지난 판(닫힘·잠김)이 아니고, 템이 아직 안 갔고, 내가 이겨 마무리한 판이 아니고,
-- 결과를 공지한 판이 아니다(코드 검토 뒤: 공지한 승자에게 넘길 템의 부른 판이 지워지지 않게).
-- 모의 시험: tests/LootCount/test_raid_rolls.py (can_change_item, change_item)
local function CanChangeItem()
    return round ~= nil and not PastLocked() and not HandedOut(round) and not round.resolved and not round.announced
end

-- 판의 템만 바꾼다(굴림, 종류, 규칙은 그대로이고 채팅은 올리지 않는다). record는 내 몫에서 고른 기록(링크면 nil),
-- target은 메뉴를 연 때의 판(그새 새 판이 열렸으면 하지 않는다). 이 판이 부른 판을 붙인 앞 템 기록(NoteMark)은
-- 이 판이 붙인 그대로일 때만 부르기 전 값으로 되살린다. 그 뒤 본 창에서 1득·0득을 손으로 바꿨으면 그 값이 이긴다
-- (마지막에 한 것이 이긴다, 두 번째 검토 뒤: 판 종류와 비교하던 것을 markedCall로). 부른 판이면 새 템에 붙인다(MarkRound:
-- 고른 기록, 링크면 그 템의 내 기록 중 보관 먼저). 내 몫에서 고르면 고른 판이다(내가 이기면 그 기록의 보관을 푼다).
-- 링크로 고르면 출처는 그대로다(시체 판은 시체 판). 마지막 링크가 앞 템이면 따라가서, 늦은 굴림이 연 새 판이 앞 템이
-- 되지 않게 한다.
local function ChangeItem(link, record, target)
    if round ~= target or not CanChangeItem()
        or (SameItem(round.item, link) and (record == nil or record == round.record)) then
        return
    end
    local old = round.record
    if old and old ~= record and round.marked == old then
        local untouched = old.call == round.markedCall and old.manual == nil and old.noCount == nil
            and old.offspec == nil
        if untouched and ns.RestoreCall then
            ns.RestoreCall(old, round.markedBefore)
        end
        round.marked, round.markedBefore, round.markedCall = nil, nil, nil
    end
    if lastItem and round.item and SameItem(lastItem.link, round.item) then
        lastItem.link = link
    end
    round.item, round.record = link, record
    if record then
        round.source = "pick"
    end
    if round.explicit then
        MarkRound()
    end
    RefreshRolls()
end

-- 템 줄을 누르면 뜨는 메뉴: 내 몫(이 기록, [부르기]와 같은 목록)과 최근 링크(내 몫에 있는 템은 빼고).
local function OpenItemMenu(owner)
    if not (CanChangeItem() and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local target = round
    local mine = ns.MyItems and ns.MyItems(round.test) or {}
    local links = {}
    for _, link in ipairs(recentLinks) do
        local owned = false
        for _, item in ipairs(mine) do
            owned = owned or SameItem(item.link, link)
        end
        if not owned then
            table.insert(links, link)
        end
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.ROLL_ITEM_MENU)
        if #mine == 0 and #links == 0 then
            root:CreateTitle(L.ROLL_ITEM_NONE)
            return
        end
        if #mine + #links > CALL_MENU_ROWS and root.SetScrollMode then
            root:SetScrollMode(CALL_MENU_ROWS * 20)
        end
        if #mine > 0 then
            root:CreateTitle(L.ROLL_ITEM_MINE)
            for _, item in ipairs(mine) do
                root:CreateButton(item.link .. (item.held and ("  " .. HELD_COLOR .. L.ROLL_CALL_HELD .. "|r") or ""),
                    function()
                        ChangeItem(item.link, item, target)
                    end)
            end
        end
        if #links > 0 then
            root:CreateTitle(L.ROLL_ITEM_RECENT)
            for _, link in ipairs(links) do
                root:CreateButton(link, function()
                    ChangeItem(link, nil, target)
                end)
            end
        end
    end)
end

local function OpenModeMenu(owner)
    if not (round and not PastLocked() and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.ROLL_MODE_TIP)
        for _, mode in ipairs(MODES) do
            root:CreateRadio(L["ROLL_MODE_" .. mode], function()
                return round ~= nil and round.mode == mode
            end, function()
                round.mode = mode
                RefreshRolls()
            end)
        end
        root:CreateDivider()
        root:CreateCheckbox(L.ROLL_TIE_OUT, function()
            return round ~= nil and round.tieOut == true
        end, function()
            round.tieOut = not round.tieOut
            RefreshRolls()
        end)
    end)
end

local function NewRow(index)
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(ROLL_WIDTH - 16, ROLL_ROW)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -ROLL_HEADER - (index - 1) * ROLL_ROW)
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetAllPoints()
    row.rank = ns.NewText(row, 11, 0.6, 0.6, 0.6)
    row.rank:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.rank:SetWidth(18)
    row.rank:SetJustifyH("RIGHT")
    row.name = ns.NewText(row, 12)
    row.name:SetPoint("LEFT", row, "LEFT", 26, 0)
    row.name:SetWidth(100)
    row.roll = ns.NewText(row, 13)
    row.roll:SetPoint("LEFT", row, "LEFT", 128, 0)
    row.roll:SetWidth(32)
    row.roll:SetJustifyH("RIGHT")
    row.count = ns.NewText(row, 11, 0.8, 0.8, 0.8)
    row.count:SetPoint("LEFT", row, "LEFT", 168, 0)
    row.count:SetWidth(48)
    row.flags = ns.NewText(row, 10, 1, 0.5, 0.5)
    row.flags:SetPoint("LEFT", row, "LEFT", 218, 0)
    row.flags:SetWidth(ROLL_WIDTH - 16 - 220)
    return row
end

local function CreateRollFrame()
    frame = CreateFrame("Frame", "LootCountRollFrame", UIParent)
    frame:SetSize(ROLL_WIDTH, ROLL_HEADER + ROLL_ROW + ROLL_FOOTER)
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
    table.insert(UISpecialFrames, "LootCountRollFrame")   -- ESC로 닫기
    ns.Decorate(frame)
    ns.Divider(frame, -ROLL_HEADER + 3)

    ui.title = ns.NewText(frame, 14, 1, 0.82, 0)
    ui.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    ui.title:SetText(L.ROLL_TITLE)
    ui.close = ns.NewButton(frame, "X", 20, function()
        frame:Hide()
    end, { L.ROLL_CLOSE })
    ui.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)
    ui.mode = ns.NewButton(frame, "", 116, function(self)
        OpenModeMenu(self)
    end, { L.ROLL_MODE_TIP, L.ROLL_MODE_TIP_LINE })
    ui.mode:SetPoint("RIGHT", ui.close, "LEFT", -4, 0)
    -- 2026-12-03 공격대 지원: 판 종류(주특·부특, 2026-12-06부터 전원도)와 [부르기]
    ui.kind = ns.NewButton(frame, "", 36, ToggleKind,
        { L.ROLL_KIND_TIP, L.ROLL_KIND_TIP_LINE, L.ROLL_KIND_TIP_LINE2, L.ROLL_KIND_TIP_LINE3, L.ROLL_KIND_TIP_LINE4 })
    ui.kind:SetPoint("RIGHT", ui.mode, "LEFT", -4, 0)
    LockTip(ui.mode)
    LockTip(ui.kind)
    ui.call = ns.NewButton(frame, L.ROLL_CALL, 48, function(self)
        OpenCallMenu(self)
    end, { L.ROLL_CALL_TIP, L.ROLL_CALL_TIP_LINE, L.ROLL_CALL_TIP_LINE2 })
    ui.call:SetPoint("RIGHT", ui.kind, "LEFT", -4, 0)

    -- 템 링크: 마우스를 올리면 템 툴팁, Shift+클릭하면 채팅에 링크, 그냥 누르면 템 바꾸기 메뉴(2026-12-07)
    ui.item = CreateFrame("Button", nil, frame)
    ui.item:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -27)
    ui.item:SetSize(ROLL_WIDTH - 20, 16)
    ui.itemText = ns.NewText(ui.item, 12)
    ui.itemText:SetPoint("LEFT", ui.item, "LEFT", 0, 0)
    ui.itemText:SetWidth(ROLL_WIDTH - 20)
    ui.item:SetScript("OnEnter", function(self)
        if not round then
            return
        end
        local hyperlink = round.item and round.item:match("|H(item:[^|]+)|h")
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        if hyperlink then
            GameTooltip:SetHyperlink(hyperlink)
        else
            GameTooltip:SetText(L.ROLL_NO_ITEM, 1, 1, 1)
        end
        if CanChangeItem() then
            GameTooltip:AddLine(L.ROLL_ITEM_TIP, 0.8, 0.8, 0.8)
        else
            GameTooltip:AddLine(L.ROLL_ITEM_LOCKED, 1, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    ui.item:SetScript("OnLeave", ns.HideTooltip)
    ui.item:SetScript("OnClick", function(self)
        if round and round.item and IsModifiedClick("CHATLINK") then
            ns.InsertLink(round.item)
        elseif round then
            OpenItemMenu(self)
        end
    end)

    for index = 1, RAID_ROWS do
        rows[index] = NewRow(index)
    end
    -- 굴림이 보이는 줄 수(MaxRows)보다 많으면 줄 오른쪽에 얇은 스크롤 막대가 나온다. 휠로 내리거나 금색 손잡이를 끈다.
    -- 막대 높이는 보이는 줄 수에 맞춰 RefreshRolls가 정한다.
    ui.track = frame:CreateTexture(nil, "ARTWORK")
    ui.track:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -3, -ROLL_HEADER)
    ui.track:SetSize(4, PARTY_ROWS * ROLL_ROW)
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
            RefreshRolls()
        end
    end)
    frame:EnableMouseWheel(true)
    frame:SetScript("OnMouseWheel", function(_, delta)
        scroll = scroll - delta
        RefreshRolls()
    end)
    ui.empty = ns.NewText(frame, 12, 0.7, 0.7, 0.7)
    ui.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -ROLL_HEADER - 4)
    ui.empty:SetWidth(ROLL_WIDTH - 24)
    ui.empty:SetWordWrap(true)
    ui.empty:SetSpacing(2)
    ui.empty:SetText(L.ROLL_EMPTY)

    ui.state = ns.NewText(frame, 11, 0.7, 0.7, 0.7)
    ui.state:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 30)
    ui.state:SetWidth(ROLL_WIDTH - 20)
    ui.result = ns.NewText(frame, 12, 1, 0.82, 0)
    ui.result:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 12)
    ui.result:SetWidth(ROLL_WIDTH - 170)
    ui.announce = ns.NewButton(frame, L.ROLL_ANNOUNCE, 72, Announce,
        { L.ROLL_ANNOUNCE, L.ROLL_ANNOUNCE_TIP, L.ROLL_ANNOUNCE_TIP2 })
    ui.announce:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)
    ui.newRound = ns.NewButton(frame, L.ROLL_NEW_ROUND, 60, function()
        if round then
            -- 다시 굴리기: 버린 판은 마무리하지 않고(resolved), 같은 템·종류·출처로 새 판(코드 검토 뒤).
            -- 승자 없이 끝난 판이면 동점자만 받는다(RematchOnly, 2026-12-06).
            local _, winner, tied, out = Rank()
            local only = RematchOnly(winner, tied, out)
            round.resolved = true
            NewRound(round.item, round.mode, round.tieOut, round.kind, { record = round.record, source = round.source,
                test = round.test, explicit = round.explicit, records = round.records, only = only,
                marked = round.marked, markedBefore = round.markedBefore, markedCall = round.markedCall })
            RefreshRolls()
        end
    end, { L.ROLL_NEW_ROUND, L.ROLL_NEW_ROUND_TIP, L.ROLL_NEW_ROUND_TIP2 })
    ui.newRound:SetPoint("RIGHT", ui.announce, "LEFT", -4, 0)

    -- "N초 전"과 판 끝을 맞추려고 보이는 동안 1초마다 다시 그린다.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, delta)
        elapsed = elapsed + delta
        if elapsed >= 1 then
            elapsed = 0
            RefreshRolls()
        end
    end)
    frame:SetScript("OnShow", function()
        RefreshRolls()
    end)
    if ns.DockRegister then
        ns.DockRegister("rolls", frame, 2, PlaceFrame, false, L.ROLL_TITLE)   -- 본 창 오른쪽에 붙는다(Dock.lua)
    end
end

RefreshRolls = function()
    if not (frame and frame:IsShown()) then
        return
    end
    if round and round.test and not ns.GetTestSession() then
        round = nil                   -- 테스트가 끝나면 테스트 판은 버린다
    end
    if not round then
        ui.itemText:SetText("")
        ui.mode.text:SetText(L["ROLL_MODE_" .. (ns.GetDB().rollMode or "need")])
        ui.mode:SetAlpha(1)
        ui.kind:Hide()
        ui.empty:Show()
        for _, row in ipairs(rows) do
            row:Hide()
        end
        ui.state:SetText("")
        ui.result:SetText("")
        ui.track:Hide()
        ui.thumb:Hide()
        frame:SetHeight(ROLL_HEADER + 40 + ROLL_FOOTER)
        return
    end
    ui.empty:Hide()
    ui.itemText:SetText(round.item or ("|cff8f8f8f" .. L.ROLL_NO_ITEM .. "|r"))
    ui.mode.text:SetText(L["ROLL_MODE_" .. round.mode])
    -- 부르지 않은 판은 흐린 "없음"(기록에 판 종류를 붙이지 않는다). 모의 시험: test_raid_rolls.py (kind_label)
    if round.explicit then
        local kindColor = (round.kind == "off" and OFF_COLOR) or (round.kind == "all" and ALL_COLOR) or nil
        local kindText = L["ROLL_KIND_" .. round.kind] or L.ROLL_KIND_main
        ui.kind.text:SetText(kindColor and (kindColor .. kindText .. "|r") or kindText)
    else
        ui.kind.text:SetText("|cff8f8f8f" .. L.ROLL_KIND_none .. "|r")
    end
    ui.kind:Show()
    -- 지난 판은 종류·규칙을 잠근다(4-2): 흐리게 보이고 눌러도 바뀌지 않는다(툴팁에 까닭, LockTip).
    local lockAlpha = PastLocked() and 0.4 or 1
    ui.kind:SetAlpha(lockAlpha)
    ui.mode:SetAlpha(lockAlpha)
    local list, winner, tied, out = Rank()
    local tiedSet = {}
    for _, roll in ipairs(tied or {}) do
        tiedSet[roll] = true
    end
    local limit = MaxRows()
    local visible = math.min(#list, limit)
    scroll = math.max(0, math.min(scroll, #list - visible))
    for index, row in ipairs(rows) do
        local roll = index <= visible and list[index + scroll] or nil
        if roll then
            row.rank:SetText((index + scroll) .. ".")
            row.name:SetText(ns.ColoredName(roll.entry and roll.entry.member or { name = roll.name }, roll.key))
            row.name:SetAlpha(roll.eligible and not roll.tiedOut and 1 or 0.5)
            row.roll:SetText(roll.roll)
            row.count:SetText(roll.count and L.ROLL_COUNT:format(roll.count) or "")
            row.flags:SetText(table.concat(Flags(roll, true), ", "))
            if roll == winner or tiedSet[roll] then
                row.back:SetColorTexture(1, 0.82, 0, 0.18)
            else
                row.back:SetColorTexture(1, 1, 1, (index + scroll) % 2 == 0 and 0.04 or 0)
            end
            row:Show()
        else
            row:Hide()
        end
    end
    if #list > limit then
        local height = limit * ROLL_ROW
        local thumbHeight = math.max(12, math.floor(height * limit / #list))
        ui.track:SetHeight(height)
        ui.thumb.range, ui.thumb.free = #list - limit, height - thumbHeight
        ui.thumb:SetHeight(thumbHeight)
        ui.thumb:ClearAllPoints()
        ui.thumb:SetPoint("TOP", ui.track, "TOP", 0, -ui.thumb.free * scroll / ui.thumb.range)
        ui.track:Show()
        ui.thumb:Show()
    else
        ui.track:Hide()
        ui.thumb:Hide()
    end
    local since = GetTime() - round.last
    local state
    if not round.closed and since < IdleSeconds(round) then    -- AddRoll과 같은 시간(모의 시험: round_state)
        state = #round.rolls > 0 and L.ROLL_STATUS_ROLLING:format(math.floor(since)) or L.ROLL_STATUS_WAITING
    else
        state = L.ROLL_STATUS_DONE
    end
    if #out > 0 then
        state = state .. " · " .. L.ROLL_STATUS_OUT_N:format(#out)
    end
    if round.only then
        state = state .. " · " .. L.ROLL_STATUS_ONLY    -- [새 판]이 동점자만 받는 재주사위
    end
    ui.state:SetText(state)
    if winner then
        ui.result:SetText(L.ROLL_STATUS_WINNER:format(DisplayName(winner)))
    elseif tied then
        ui.result:SetText(L.ROLL_STATUS_TIE)
    elseif #out > 0 then
        ui.result:SetText(L.ROLL_STATUS_ALL_OUT)
    else
        ui.result:SetText(L.ROLL_STATUS_NONE)
    end
    frame:SetHeight(ROLL_HEADER + math.max(visible, 1) * ROLL_ROW + ROLL_FOOTER)
end

local function ShowRolls()
    if not frame then
        CreateRollFrame()
    end
    frame:Show()
    RefreshRolls()
end

local function AddRoll(name, roll, low, high)
    local key = ns.KeyOf(name)
    if not key then
        return
    end
    local now = GetTime()
    -- 모의 시험: tests/LootCount/test_raid_rolls.py (round_fresh)
    local fresh = not round or round.closed or now - round.last > IdleSeconds(round)
        or round.test ~= (ns.GetTestSession() ~= nil)
    if fresh then
        -- 판 종류는 템 링크를 올린 내 줄의 말을 따른다(RoundKind, 남의 줄은 종류가 없다). 말이 있으면 종류를 정해
        -- 부른 판이고 그 템의 내 기록에 부른 판을 붙인다(MarkRound). 말 없이 링크만 올리고 굴린 판(인원수 주사위
        -- 등)은 부른 판이 아니다(2026-12-06).
        -- 같은 템의 판이 이어지면 출처와 기록을 이어 받는다(CarryFrom: 시체 판은 시체 판으로).
        -- 기록에 부른 판을 붙이는 것은 판이 둔(ChatCall "keep") 내 줄, 곧 지난 판의 마지막 굴림 뒤에 쓴 내 줄일
        -- 때만이다. 지난 판의 부름이나 돌아온 줄이면 늦은 굴림이라 판 종류만 잇는다(세 번째 코드 검토 뒤: 늦은
        -- 굴림이 다음 보관 템을 써 버려, 그 뒤 다른 종류로 부르면 앞 판 승자의 템이 바뀌었다).
        -- 모의 시험: tests/LootCount/test_raid_rolls.py (fresh_call)
        local recent = lastItem and now - lastItem.at <= ITEM_LINK_SECONDS and lastItem or nil
        local kind = recent and recent.kind or nil
        local link = recent and recent.link or nil
        local mark = kind ~= nil and not recent.sent and (not round or recent.at > round.last)
        NewRound(link, nil, nil, kind,
            CarryFrom(link, { explicit = kind ~= nil, test = ns.GetTestSession() ~= nil }))
        if mark then
            MarkRound()
        end
    end
    round.last = now
    local entry = round.byKey[key]
    if entry then
        entry.extra = true            -- 다시 굴림: 첫 굴림만 센다
    else
        entry = { key = key, name = ns.Short(name) or key, roll = roll, low = low, high = high, at = now }
        round.byKey[key] = entry
        table.insert(round.rolls, entry)
    end
    if fresh and ns.GetDB().rollPopup ~= false then
        ShowRolls()
    else
        RefreshRolls()
    end
end

-- 내 채팅 줄의 종류 말로 판을 어떻게 할지(2026-12-06, 판 바로잡기 4-1). 첫 굴림을 기다리지 않고 부르는 순간
-- 판을 연다: nil(종류 말 없음, 테스트 중), "adopt"(굴림이 먼저 온 판에 템을 붙임), "adjust"(같은 템: 아직 아무도
-- 안 굴렸거나, 굴리는 중인 부르지 않은 판. 굴림은 두고 종류만 맞춤), "keep"(같은 템·종류로 부른 판: 재촉이나
-- 손으로 쓴 결과 줄. 끝난 판이어도 다시 굴리면 첫 굴림이 lastItem으로 새 판을 연다), "new"(새 판).
-- 코드 검토 뒤: 부르지 않은 판에도 종류를 붙이고, 끝난 판의 같은 종류 줄로 승자를 잃지 않게.
-- 두 번째 코드 검토 뒤: 닫히거나 잠긴 판도 같은 종류 줄이면 둔다(손으로 쓴 결과 줄이 정해진 판을 갈지 않게).
-- 다만 판의 템이 이미 갔거나(HandedOut) [결과 공지]를 했으면 같은 템 두 번째 부름이라 새 판이다.
-- 모의 시험: tests/LootCount/test_raid_rolls.py (chat_call)
local function ChatCall(link, kind, now, testing)
    if not kind or testing then
        return nil
    end
    if not round or round.test then
        return "new"
    end
    if not round.item then
        return (not round.closed and now - round.started <= LATE_ITEM_SECONDS) and "adopt" or "new"
    end
    if not SameItem(round.item, link) then
        return "new"
    end
    local same = round.explicit and kind == round.kind
    if #round.rolls == 0 then
        return (same or not (round.locked or round.closed)) and "adjust" or "new"
    end
    if same and not HandedOut(round) and not round.announced then
        return "keep"
    end
    if round.closed or round.locked or round.explicit then
        return "new"
    end
    return now - round.last <= ROUND_IDLE_SECONDS and "adjust" or "new"
end

-- author: 그 줄을 쓴 사람. 판 종류는 내가 쓴 줄에서만 읽는다(코드 검토 뒤: 남의 "부특도 돼요?" 같은 줄로
-- 판이 바뀌지 않게). 애드온이 올린 줄(부르는 글, 결과 공지)이 돌아온 것(sent)은 판을 바꾸지 않는다(ns.WasSent,
-- 2026-12-06: 공지 첫 줄의 "주특"으로 빈 판이 열리거나, 늦게 돌아온 공지로 새로 부른 판이 닫히지 않게). 같은
-- 템인지는 템 아이디로 본다. lastItem.kind는 첫 굴림이 새 판을 열 때 쓴다: 내가 쓴 줄은 종류 말, 돌아온 줄은
-- 지금 판이 그 템의 부른 판이면 그 종류(30초 뒤 늦은 굴림이 여는 새 판도 부른 판으로 남게). lastItem.sent는
-- 돌아온 줄이라는 표시다(그 판은 기록에 부른 판을 붙이지 않는다, AddRoll).
-- 종류 말이 없는 링크: 굴림이 먼저 온 판이면 그 판의 템으로 붙이고, 굴리는 중인 판에 다른 템이 올라오면 판을
-- 닫는다(다음 굴림은 새 판, 닫힌 판은 종류·규칙을 잠근다). 아무도 안 굴린 판은 닫지 않고, 내 링크면 잠그기만 한다
-- (locked: 종류 버튼·규칙 메뉴만, 굴림은 그 판으로. 설계 4-2. 코드 검토 뒤: 앞 템 이야기로 올린 내 링크에 막
-- 부른 판이 닫혀 굴림이 엉뚱한 템 판으로 가지 않게).
-- 모의 시험: test_raid_rolls.py (chat_kind, last_item_kind, was_sent, chat_call, adjust_round, carry_from,
-- link_effect, same_item, remember_link)
local function OnGroupChat(text, author)
    local link = ns.ItemLink(text)
    if not link then
        return
    end
    RememberLink(link)                -- 템 바꾸기 메뉴의 최근 링크(2026-12-07)
    local now = GetTime()
    local mine = type(author) == "string" and ns.MyKey ~= nil and ns.KeyOf(author) == ns.MyKey()
    local sent = mine and ns.WasSent ~= nil and ns.WasSent(text)
    local kind = mine and not sent and RoundKind(text) or nil
    local fallback = kind
    if sent and round and round.explicit and SameItem(round.item, link) then
        fallback = round.kind
    end
    lastItem = { link = link, at = now, kind = fallback, sent = sent or nil }
    local action = ChatCall(link, kind, now, ns.GetTestSession() ~= nil)
    if action == "new" then
        NewRound(link, nil, nil, kind, CarryFrom(link, { test = false, explicit = true }))
        MarkRound()
        if ns.GetDB().rollPopup ~= false then
            ShowRolls()
        else
            RefreshRolls()
        end
    elseif action == "adopt" then
        round.item = link
        SetKind(kind)
        RefreshRolls()
    elseif action == "adjust" then
        if #round.rolls == 0 then
            round.last = now          -- 다시 부른 때부터 첫 굴림을 기다린다(굴림이 있으면 마지막 굴림 때를 둔다)
        end
        round.locked = nil            -- 다시 부른 판은 다시 지금 판이다(모의 시험: adjust_round)
        if kind ~= round.kind or not round.explicit then
            SetKind(kind)
        end
        RefreshRolls()
    elseif action == nil and round and not round.test and not sent then
        if not round.item and now - round.started <= LATE_ITEM_SECONDS then
            round.item = link
            RefreshRolls()
        elseif not SameItem(round.item, link) then
            if #round.rolls > 0 then
                round.closed = true
            elseif mine then
                round.locked = true
            end
            RefreshRolls()
        end
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_SYSTEM")
for _, event in ipairs(GROUP_CHAT) do
    events:RegisterEvent(event)
end
events:SetScript("OnEvent", function(_, event, text, author)
    if not ns.GetDB() then
        return
    end
    text = ns.Plain(text)
    if type(text) ~= "string" then
        return
    end
    if event == "CHAT_MSG_SYSTEM" then
        local name, roll, low, high = ParseRoll(text)
        if name then
            AddRoll(name, roll, low, high)
            if ns.GetTestSession() then
                ns.Say(L.ROLL_REAL_READ:format(ns.Short(name) or name, roll, low, high))
            end
        end
    else
        OnGroupChat(text, ns.Plain(author))
    end
end)

-------------------------------------------------------------------------------
-- LootCount.lua와 잇는 곳
-------------------------------------------------------------------------------
ns.ToggleRolls = function()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        ShowRolls()
    end
end

-- MasterLoot.lua(전리품 나누기)와 잇는 곳: 그 템으로 새 판을 시작하고(kind: "main" 주특, "off" 부특, "all" 전원),
-- 그 템의 판 승자를 알려 준다.
ns.StartRollRound = function(link, kind)
    -- 시체에 있는 템의 판: 보관과 부른 판은 받은 사람 줄이 기록될 때 AddLoot가 정한다. 실제 기록의 판이다.
    NewRound(link, nil, nil, kind, { source = "corpse", test = false, explicit = true })
    ShowRolls()
end

-- 판 종류의 기본 승자 규칙(MasterLoot.lua 부르는 글)
ns.RollModeFor = ModeFor

-- LootCount.lua AddLoot와 잇는 곳(2026-12-03): 지금 판이 그 템(아이디)의 판이면 { kind, winner(키), explicit,
-- records }. explicit는 종류를 정해 부른 판인지, records는 그 판 동안 기록된 템 목록이다(AddLoot가 더한다, 2026-12-06).
-- 지금 판이 아니면 지난 판(새것부터) 가운데 마지막 굴림이 PAST_ROUND_SECONDS초 안인 판을 본다(넘기기 전에 다음
-- 템을 불렀을 때). 지난 판의 승자는 바뀔 때 정해 둔 것(winnerKey)이다. 이미 기록이 붙은 지난 판(넘긴 템, 고른
-- 기록)은 보지 않는다(코드 검토 뒤: 5분 안에 또 나온 같은 템이 그 판의 승자와 종류를 물려받지 않게).
-- 지금 판의 승자가 그 판에서 이미 템을 받았으면(판의 기록 record, 그 판 동안 기록된 템 records) 또 나온 같은
-- 템의 승자가 아니다(두 번째 코드 검토 뒤: 내가 이긴 뒤 얻은 같은 템도 보관).
-- 테스트 판과 실제 기록은 섞지 않는다. 모의 시험: tests/LootCount/test_raid_rolls.py (round_for)
ns.RoundFor = function(id, test)
    local function Matches(r)
        return r ~= nil and r.item ~= nil and ItemIDOf(r.item) == id and (r.test == true) == (test == true)
    end
    local function Received(r, key)
        if r.record and r.record.owner == key then
            return true
        end
        for _, record in ipairs(r.records) do
            if record.owner == key then
                return true
            end
        end
        return false
    end
    if Matches(round) then
        local _, winner = Rank()
        local key = winner and winner.key or nil
        if key and Received(round, key) then
            key = nil
        end
        return { kind = round.kind, winner = key, explicit = round.explicit == true, records = round.records }
    end
    local now = GetTime()
    for _, past in ipairs(pastRounds) do
        if Matches(past) and now - past.last <= PAST_ROUND_SECONDS and not past.record and #past.records == 0 then
            return { kind = past.kind, winner = past.winnerKey, explicit = past.explicit == true,
                records = past.records }
        end
    end
    return nil
end

-- 돌려주는 값: 승자({ key, name, roll, count }, 없으면 nil), 지금 판이 이 템의 판인지.
ns.RollWinner = function(link)
    if not (round and round.item) or ItemIDOf(round.item) ~= ItemIDOf(link) then
        return nil, false
    end
    local _, winner = Rank()
    if not winner then
        return nil, true
    end
    return { key = winner.key, name = DisplayName(winner), roll = winner.roll, count = winner.count }, true
end

-- /득 테스트: 게임의 주사위 문구로 줄 5개(다시 굴림 하나, 1-50 굴림 하나)를 만들어 같은 길로 읽는다.
ns.onTest = ns.onTest or {}
table.insert(ns.onTest, function(session, Pick)
    if type(RANDOM_ROLL_RESULT) ~= "string" then
        print("    " .. L.ROLL_TEST_NO_FORMAT)
        return
    end
    -- 공격대 테스트는 14명이 굴려 12줄과 스크롤 막대가 보이게 한다(2026-12-03). 5인은 9명까지(사람 수만큼).
    local most = session.kind == "raid" and RAID_ROWS + 2 or 9
    local names = {}
    for _, entry in ipairs(ns.BuildRows(session)) do
        table.insert(names, entry.member.name or entry.key)
        if #names == most then
            break
        end
    end
    if #names < 4 then
        return
    end
    local lines = {}
    local samples = {
        { names[1], 87, 1, 100 }, { names[2], 95, 1, 100 }, { names[3], 12, 1, 100 },
        { names[2], 40, 1, 100 }, { names[4], 50, 1, 50 },
    }
    -- 사람이 더 있으면(5인 9명, 공격대 14명까지) 더 굴려, 보이는 줄 수를 넘는 스크롤 막대도 보이게 한다.
    for index = 5, #names do
        table.insert(samples, { names[index], (index * 37) % 100 + 1, 1, 100 })
    end
    for _, values in ipairs(samples) do
        local text = ns.FormatLine(RANDOM_ROLL_RESULT, unpack(values))
        if text then
            table.insert(lines, text)
        end
    end
    round = nil
    lastItem = { link = Pick and Pick(1) or nil, at = GetTime() }
    local read = 0
    for _, line in ipairs(lines) do
        local name, roll, low, high = ParseRoll(line)
        if name then
            read = read + 1
            AddRoll(name, roll, low, high)
        end
    end
    if ns.IsKorean then
        print("    " .. L.ROLL_TEST_RESULT:format(#lines, read))
    else
        print("    " .. L.ROLL_TEST_RESULT:format(read, #lines))
    end
    ShowRolls()
end)

ns.slash = ns.slash or {}
ns.slash["주사위"] = ns.ToggleRolls
ns.slash.roll = ns.ToggleRolls
ns.slash.rolls = ns.ToggleRolls
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 주사위", en = "/lootledger roll", key = "HELP_ROLLS" })

ns.onLoaded = ns.onLoaded or {}
table.insert(ns.onLoaded, function(db)
    if db.rollPopup == nil then
        db.rollPopup = true
    end
    db.rollMode = db.rollMode or "need"
    if db.rollTieOut == nil then
        db.rollTieOut = true          -- 동수 탈락(동탈)이 기본
    end
    -- 공격대(2026-12-03): 부특 판 규칙은 높은 수가 기본. 보관(holdAsLooter)은 nil이면 켜짐, 공격대 득 등급
    -- (raidMinQuality)은 nil이면 고급, 부특도 1득(offspecCounts)은 nil이면 꺼짐(LootCount.lua Counts).
    db.offspecMode = db.offspecMode or "high"
end)

-- 설정 > 애드온 > Loot Ledger > 주사위
ns.onSettings = ns.onSettings or {}
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_ROLL_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_ROLL_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_ROLL_ABOUT)

    local popup = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    popup:SetSize(26, 26)
    popup:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -14)
    popup:SetScript("OnClick", function(self)
        db.rollPopup = self:GetChecked() and true or false
    end)
    local popupLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    popupLabel:SetPoint("LEFT", popup, "RIGHT", 4, 0)
    popupLabel:SetText(L.SETTINGS_ROLL_POPUP)

    local ruleHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    ruleHeading:SetPoint("TOPLEFT", popup, "BOTTOMLEFT", 4, -16)
    ruleHeading:SetText(L.SETTINGS_ROLL_RULE)
    local ruleChecks, previous = {}, nil
    for _, mode in ipairs(MODES) do
        local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check.mode = mode
        local label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        label:SetPoint("LEFT", check, "RIGHT", 2, 0)
        label:SetText(L["ROLL_MODE_" .. mode])
        if previous then
            check:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
        else
            check:SetPoint("TOPLEFT", ruleHeading, "BOTTOMLEFT", -4, -6)
        end
        check.label = label
        check:SetScript("OnClick", function(self)
            db.rollMode = self.mode
            for _, other in ipairs(ruleChecks) do
                other:SetChecked(other.mode == db.rollMode)
            end
        end)
        table.insert(ruleChecks, check)
        previous = check
    end
    local tieOut = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    tieOut:SetSize(26, 26)
    tieOut:SetPoint("TOPLEFT", ruleChecks[1], "BOTTOMLEFT", 0, -6)
    tieOut:SetScript("OnClick", function(self)
        db.rollTieOut = self:GetChecked() and true or false
    end)
    local tieOutLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    tieOutLabel:SetPoint("LEFT", tieOut, "RIGHT", 4, 0)
    tieOutLabel:SetText(L.SETTINGS_ROLL_TIE_OUT)
    local notes = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    notes:SetPoint("TOPLEFT", tieOut, "BOTTOMLEFT", 4, -12)
    notes:SetJustifyH("LEFT")
    notes:SetSpacing(3)
    notes:SetTextColor(0.7, 0.7, 0.7)
    notes:SetText(L.SETTINGS_ROLL_NOTES)

    local open = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    open:SetSize(150, 24)
    open:SetPoint("TOPLEFT", notes, "BOTTOMLEFT", 0, -16)
    open:SetText(L.SETTINGS_ROLL_OPEN)
    open:SetScript("OnClick", ns.FromSettings(ShowRolls))
    local reset = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    reset:SetText(L.SETTINGS_ROLL_RESET)
    reset:SetScript("OnClick", function()
        db.rollPosition = nil
        if frame then
            PlaceFrame()
        end
        if ns.DockReset then
            ns.DockReset("rolls")        -- 처음 자리 = 본 창 오른쪽에 다시 붙이기
        end
        ns.Say(L.ROLL_POSITION_RESET)
    end)

    local function Sync()
        popup:SetChecked(db.rollPopup ~= false)
        tieOut:SetChecked(db.rollTieOut ~= false)
        for _, check in ipairs(ruleChecks) do
            check:SetChecked(check.mode == (db.rollMode or "need"))
        end
    end
    Sync()
    page:SetScript("OnShow", Sync)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_ROLL_NAME)
end)

-- 설정 > 애드온 > Loot Ledger > 공격대(2026-12-03): 공장 보관, 공격대 득 등급, 부특 판 규칙, 부특도 1득.
-- 득 수가 바뀌는 설정은 바꾸자마자 본 창과 주사위 창을 다시 그린다.
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local function Changed()
        if ns.Refresh then
            ns.Refresh()
        end
        RefreshRolls()
    end
    -- anchor 아래에 회색 작은 글(설명)
    local function Note(anchor, text, x)
        local note = anchor:GetParent():CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        note:SetPoint("TOPLEFT", anchor, "BOTTOMLEFT", x, -4)
        note:SetJustifyH("LEFT")
        note:SetSpacing(2)
        note:SetTextColor(0.7, 0.7, 0.7)
        note:SetText(text)
        return note
    end
    -- 라디오처럼 쓰는 체크 상자 줄: values마다 하나, 고르면 나머지를 끈다.
    local function Radios(parent, heading, values, labelOf, onPick)
        local checks, previous = {}, nil
        for _, value in ipairs(values) do
            local check = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
            check:SetSize(26, 26)
            check.value = value
            check.label = parent:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
            check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
            check.label:SetText(labelOf(value))
            if previous then
                check:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
            else
                check:SetPoint("TOPLEFT", heading, "BOTTOMLEFT", -4, -6)
            end
            check:SetScript("OnClick", function(self)
                onPick(self.value)
                for _, other in ipairs(checks) do
                    other:SetChecked(other.value == self.value)
                end
                Changed()
            end)
            table.insert(checks, check)
            previous = check
        end
        return checks
    end

    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_RAID_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_RAID_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_RAID_ABOUT)

    -- 공장 보관: 앞으로 얻는 템에만 붙는다(이미 보관인 템은 거래, 이긴 판, 템 메뉴로 푼다).
    local hold = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    hold:SetSize(26, 26)
    hold:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -14)
    hold:SetScript("OnClick", function(self)
        db.holdAsLooter = self:GetChecked() and true or false
    end)
    local holdLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    holdLabel:SetPoint("LEFT", hold, "RIGHT", 4, 0)
    holdLabel:SetText(L.SETTINGS_RAID_HOLD)
    local holdNote = Note(holdLabel, L.SETTINGS_RAID_HOLD_NOTE, 0)

    local gradeHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    gradeHeading:SetPoint("TOPLEFT", holdNote, "BOTTOMLEFT", -26, -16)    -- holdNote는 체크 상자 오른쪽에 있다
    gradeHeading:SetText(L.SETTINGS_RAID_GRADE)
    local grades = Radios(page, gradeHeading, { 2, 3, 4 }, function(grade)
        return L["SETTINGS_RAID_GRADE_" .. grade]
    end, function(grade)
        db.raidMinQuality = grade
    end)
    local gradeNote = Note(grades[1], L.SETTINGS_RAID_GRADE_NOTE, 4)

    local offHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    offHeading:SetPoint("TOPLEFT", gradeNote, "BOTTOMLEFT", 0, -16)
    offHeading:SetText(L.SETTINGS_RAID_OFF_RULE)
    local offModes = Radios(page, offHeading, MODES, function(mode)
        return L["ROLL_MODE_" .. mode]
    end, function(mode)
        db.offspecMode = mode
    end)
    local offCounts = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    offCounts:SetSize(26, 26)
    offCounts:SetPoint("TOPLEFT", offModes[1], "BOTTOMLEFT", 0, -6)
    offCounts:SetScript("OnClick", function(self)
        db.offspecCounts = self:GetChecked() and true or false
        Changed()
    end)
    local offCountsLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    offCountsLabel:SetPoint("LEFT", offCounts, "RIGHT", 4, 0)
    offCountsLabel:SetText(L.SETTINGS_RAID_OFF_COUNTS)
    Note(offCounts, L.SETTINGS_RAID_NOTES, 4)

    local function Sync()
        hold:SetChecked(db.holdAsLooter ~= false)
        for _, check in ipairs(grades) do
            check:SetChecked(check.value == (db.raidMinQuality or 2))
        end
        for _, check in ipairs(offModes) do
            check:SetChecked(check.value == (db.offspecMode or "high"))
        end
        offCounts:SetChecked(db.offspecCounts == true)
    end
    Sync()
    page:SetScript("OnShow", Sync)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_RAID_NAME)
end)
