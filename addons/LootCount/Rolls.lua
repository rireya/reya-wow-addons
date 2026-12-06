-- Loot Ledger · 주사위: 그룹원이 /주사위(/roll)로 굴린 결과를 한 판씩 모아, 득 수와 규칙에 따라
-- 승자를 보여 준다.
-- 결과 줄은 시스템 채팅(CHAT_MSG_SYSTEM)으로 오고, 게임의 문구(RANDOM_ROLL_RESULT)로 패턴을 만들어
-- 읽는다(전리품 줄과 같은 방식이라 한국어·영어 클라이언트 모두 된다). 숨김 값으로 오는 줄은 건드리지 않는다.
-- 판: 마지막 굴림 뒤 30초가 지나거나 그룹 채팅에 다른 템 링크가 올라오면 다음 굴림은 새 판이다.
-- 판이 시작되기 직전(또는 직후) 그룹 채팅에 올라온 템 링크를 그 판의 템으로 본다.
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
-- 판 종류(2026-12-03 공격대 지원): 주특(main)과 부특(off). 템 링크가 올라온 그룹 채팅 줄에서 마지막에 나온 말을
-- 따른다(템 이름 속 말은 보지 않는다). 설계: docs/LootCount/plans/2026-12-03-raid-support-design.md
local OFF_WORDS = { "부특", "off spec", "offspec", "off-spec" }
local MAIN_WORDS = { "주특", "main spec", "mainspec", "main-spec" }
local CALL_MENU_ROWS = 20             -- [부르기] 메뉴가 이보다 길면 스크롤한다(포에버 애드온 여럿이 SetScrollMode를 쓴다)
local HELD_COLOR = "|cffff9f40"       -- 보관 꼬리표 색(LootCount.lua view.MARKS와 같다)
local OFF_COLOR = "|cffc080ff"         -- 부특 색(같은 표)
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
    ROLL_CLOSE = "Close",
    ROLL_LINE_RANK = "%d. %s %d",
    ROLL_KIND_main = "Main",
    ROLL_KIND_off = "Off",
    ROLL_HEAD_main = "Main spec",
    ROLL_HEAD_off = "Off spec",
    ROLL_KIND_TIP = "Round kind",
    ROLL_KIND_TIP_LINE = "Main spec or off spec. Click to switch this round.",
    ROLL_KIND_TIP_LINE2 = "It also marks or unmarks your record of the item as off spec.",
    ROLL_CALL = "Call",
    ROLL_CALL_TIP = "Call an item",
    ROLL_CALL_TIP_LINE = "Pick one of your items in this record and call a roll",
    ROLL_CALL_TIP_LINE2 = "for main spec or off spec. Held items come first.",
    ROLL_CALL_MENU = "Items to call",
    ROLL_CALL_NONE = "You have no items in this record.",
    ROLL_CALL_MAIN = "Call for main spec",
    ROLL_CALL_OFF = "Call for off spec",
    ROLL_CALL_HELD = "held",
    ROLL_TIED_OUT = "Tied out",
    ROLL_FLAG_TIED_OUT = "tied out",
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
    SETTINGS_ROLL_NOTES = "A new round starts after 30 seconds without rolls,\n"
        .. "or when another item is linked in group chat.\n"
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
    SETTINGS_RAID_HOLD_NOTE = "Held items are not counted. Trading one away counts it for the receiver,\n"
        .. "and winning its roll yourself counts it for you.",
    SETTINGS_RAID_GRADE = "Lowest item quality that counts in raid records",
    SETTINGS_RAID_GRADE_2 = "Uncommon+",
    SETTINGS_RAID_GRADE_3 = "Rare+",
    SETTINGS_RAID_GRADE_4 = "Epic+",
    SETTINGS_RAID_GRADE_NOTE = "Lower bind-on-pickup items stay in the record but are not counted.",
    SETTINGS_RAID_OFF_RULE = "Off-spec round winner rule",
    SETTINGS_RAID_OFF_COUNTS = "Count off-spec items as a win",
    SETTINGS_RAID_NOTES = "Switch the round kind with [Main]/[Off] in the roll window.\n"
        .. "Your own group chat line that links an item and says \"off spec\" starts an off-spec round.",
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
    ROLL_STATUS_ROLLING = "굴리는 중 · 마지막 굴림 %d초 전",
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
    ROLL_CLOSE = "닫기",
    ROLL_LINE_RANK = "%d. %s %d",
    ROLL_KIND_main = "주특",
    ROLL_KIND_off = "부특",
    ROLL_HEAD_main = "주특",
    ROLL_HEAD_off = "부특",
    ROLL_KIND_TIP = "판 종류",
    ROLL_KIND_TIP_LINE = "주특이나 부특. 누르면 이번 판의 종류를 바꿉니다.",
    ROLL_KIND_TIP_LINE2 = "그 템의 내 기록에 부특 표시도 붙이거나 지웁니다.",
    ROLL_CALL = "부르기",
    ROLL_CALL_TIP = "템 부르기",
    ROLL_CALL_TIP_LINE = "이 기록에서 내 몫인 템을 골라 주특이나 부특으로",
    ROLL_CALL_TIP_LINE2 = "부르고 새 판을 시작합니다. 보관인 템이 먼저 나옵니다.",
    ROLL_CALL_MENU = "부를 템",
    ROLL_CALL_NONE = "이 기록에 내 몫인 템이 없습니다.",
    ROLL_CALL_MAIN = "주특으로 부르기",
    ROLL_CALL_OFF = "부특으로 부르기",
    ROLL_CALL_HELD = "보관",
    ROLL_TIED_OUT = "동수 탈락",
    ROLL_FLAG_TIED_OUT = "동수 탈락",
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
    SETTINGS_ROLL_NOTES = "마지막 굴림 뒤 30초가 지나거나, 그룹 채팅에\n"
        .. "다른 템 링크가 올라오면 다음 굴림은 새 판입니다.\n"
        .. "한 사람은 첫 굴림만 셉니다.\n"
        .. "동수 탈락: 1위가 둘 이상이면 모두 빠지고\n"
        .. "다음 순위가 이깁니다.",
    SETTINGS_ROLL_OPEN = "주사위 창 열기",
    SETTINGS_ROLL_RESET = "창 위치 처음으로",
    SETTINGS_RAID_NAME = "공격대",
    SETTINGS_RAID_ABOUT = "10·20·40인 공격대에서 주특 저득주로 나눌 때 쓰는 설정입니다.\n"
        .. "보관과 득 등급은 공격대 기록에만, 부특 설정은 5인 기록에도 적용됩니다.",
    SETTINGS_RAID_HOLD = "전리품 담당자로 먹은 템은 나눌 때까지 득에서 빼기 (보관)",
    SETTINGS_RAID_HOLD_NOTE = "거래로 넘기면 받은 사람의 득이 되고,\n"
        .. "내가 그 템 주사위에서 이기면 내 득이 됩니다.",
    SETTINGS_RAID_GRADE = "공격대 기록에서 득으로 셀 템 등급",
    SETTINGS_RAID_GRADE_2 = "고급(초록) 이상",
    SETTINGS_RAID_GRADE_3 = "희귀(파랑) 이상",
    SETTINGS_RAID_GRADE_4 = "영웅(보라) 이상",
    SETTINGS_RAID_GRADE_NOTE = "그보다 낮은 귀속 템은 기록에는 남고 득에서 빠집니다.",
    SETTINGS_RAID_OFF_RULE = "부특 판 승자 규칙",
    SETTINGS_RAID_OFF_COUNTS = "부특으로 받은 템도 1득으로 세기",
    SETTINGS_RAID_NOTES = "판 종류는 주사위 창의 [주특]/[부특]으로 바꿉니다.\n"
        .. "내가 템 링크를 올린 그룹 채팅 줄에 '부특'이 있으면 부특 판으로 시작합니다.",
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
local lastItem                        -- { link, at } 그룹 채팅에 마지막으로 올라온 템 링크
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

-- 판 종류 말: 템 링크를 뺀 줄에서 "부특"과 "주특"(영어 off spec, main spec) 가운데 마지막에 나온 말.
-- 둘 다 없으면 nil. 모의 시험: tests/LootCount/test_raid_rolls.py (round_kind)
local function RoundKind(text)
    local plain = text:gsub("|H.-|h.-|h", ""):lower()
    local off, main = LastAt(plain, OFF_WORDS), LastAt(plain, MAIN_WORDS)
    if off == 0 and main == 0 then
        return nil
    end
    return off > main and "off" or "main"
end

-- 판 종류의 기본 승자 규칙: 주특은 기본 승자 규칙(기본 저득 우선), 부특은 부특 판 규칙(기본 높은 수).
local function ModeFor(kind)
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

-- 결과 공지 첫 줄: "[템] · 주특 · 저득 우선". 누가 가져가는지는 다음 줄의 1위가 보여 준다.
local function AnnounceHead(item, kind, mode)
    local head = L["ROLL_HEAD_" .. (kind or "main")] .. " · " .. L["ROLL_MODE_" .. mode]
    if item then
        head = item .. " · " .. head
    end
    return head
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
        roll.eligible = entry ~= nil and entry.present and not roll.badRange and not roll.hasLoot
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

-- kind: "main"(주특, 기본) 또는 "off"(부특). mode를 주지 않으면 그 종류의 기본 승자 규칙이다.
-- from: { record, source, test } 판의 출처(위). test를 주지 않으면 테스트 중인지로 정한다.
local function NewRound(item, mode, tieOut, kind, from)
    FinishRound()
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
    }
end

-- 지금 판의 종류를 바꾼다. mark면 부특 표시를 붙이거나 지운다(내가 부른 판일 때): 고른 판은 그 기록, 채팅 판은
-- 그 템의 내 기록(MarkTarget), 시체 판은 받을 때 AddLoot가 붙인다. 모의 시험: test_raid_rolls.py (set_kind_mark)
local function SetKind(kind, mark)
    round.kind = kind
    round.mode = ModeFor(kind)
    if not mark then
        return
    end
    if round.record then
        round.record.offspec = kind == "off" or nil
        if ns.Refresh then
            ns.Refresh()
        end
    elseif round.source ~= "corpse" and round.item and ns.MarkOffspec then
        ns.MarkOffspec(round.item, kind == "off", round.test)
    end
end

-- 같은 템인지: 링크 글자가 아니라 템 아이디로(다른 사람이 올린 링크는 레벨 칸 등이 다를 수 있다).
local function SameItem(a, b)
    local id = ItemIDOf(a)
    return id ~= nil and id == ItemIDOf(b)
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
    local head = AnnounceHead(round.item, round.kind, round.mode)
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
    FinishRound()                     -- 내가 이긴 판이면 그 템의 내 보관을 푼다
end

-- [주특]/[부특]: 지금 판의 종류를 바꾸고, 그 템의 내 기록에 부특 표시를 붙이거나 지운다.
local function ToggleKind()
    if not round then
        return
    end
    SetKind(round.kind == "off" and "main" or "off", true)
    RefreshRolls()
end

-- [부르기]로 고른 템: 공대 채팅에 부르는 글(MasterLoot.lua CallLine)을 올리고, 그 종류로 새 판을 시작하고,
-- 고른 기록에 부특 표시를 붙이거나 지운다.
local function CallItem(item, kind)
    if InCombatLockdown() then
        ns.Say(L.ROLL_IN_COMBAT)
        return
    end
    local test = ns.GetTestSession() ~= nil
    ns.SendLines({ ns.CallLine and ns.CallLine(item.link, kind, test) or item.link }, test)
    NewRound(item.link, nil, nil, kind, { record = item, source = "pick", test = test })
    item.offspec = kind == "off" or nil
    if ns.Refresh then
        ns.Refresh()
    end
    RefreshRolls()
end

-- [부르기] 메뉴: 지금 기록에서 내 몫인 템(보관 먼저). 템에 마우스를 올리면 주특·부특으로 부르기가 나온다.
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
        end
    end)
end

local function OpenModeMenu(owner)
    if not (round and MenuUtil and MenuUtil.CreateContextMenu) then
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
    -- 2026-12-03 공격대 지원: 판 종류(주특·부특)와 [부르기]
    ui.kind = ns.NewButton(frame, "", 36, ToggleKind, { L.ROLL_KIND_TIP, L.ROLL_KIND_TIP_LINE, L.ROLL_KIND_TIP_LINE2 })
    ui.kind:SetPoint("RIGHT", ui.mode, "LEFT", -4, 0)
    ui.call = ns.NewButton(frame, L.ROLL_CALL, 48, function(self)
        OpenCallMenu(self)
    end, { L.ROLL_CALL_TIP, L.ROLL_CALL_TIP_LINE, L.ROLL_CALL_TIP_LINE2 })
    ui.call:SetPoint("RIGHT", ui.kind, "LEFT", -4, 0)

    -- 템 링크: 마우스를 올리면 템 툴팁, Shift+클릭하면 채팅에 링크
    ui.item = CreateFrame("Button", nil, frame)
    ui.item:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -27)
    ui.item:SetSize(ROLL_WIDTH - 20, 16)
    ui.itemText = ns.NewText(ui.item, 12)
    ui.itemText:SetPoint("LEFT", ui.item, "LEFT", 0, 0)
    ui.itemText:SetWidth(ROLL_WIDTH - 20)
    ui.item:SetScript("OnEnter", function(self)
        local hyperlink = round and round.item and round.item:match("|H(item:[^|]+)|h")
        if hyperlink then
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
            GameTooltip:SetHyperlink(hyperlink)
            GameTooltip:Show()
        end
    end)
    ui.item:SetScript("OnLeave", ns.HideTooltip)
    ui.item:SetScript("OnClick", function()
        if round and round.item and IsModifiedClick("CHATLINK") then
            ns.InsertLink(round.item)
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
            -- 다시 굴리기: 버린 판은 마무리하지 않고(resolved), 같은 템·종류·출처로 새 판(코드 검토 뒤)
            round.resolved = true
            NewRound(round.item, round.mode, round.tieOut, round.kind,
                { record = round.record, source = round.source, test = round.test })
            RefreshRolls()
        end
    end, { L.ROLL_NEW_ROUND, L.ROLL_NEW_ROUND_TIP })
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
    ui.kind.text:SetText(round.kind == "off" and (OFF_COLOR .. L.ROLL_KIND_off .. "|r") or L.ROLL_KIND_main)
    ui.kind:Show()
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
    if since < ROUND_IDLE_SECONDS then
        state = L.ROLL_STATUS_ROLLING:format(math.floor(since))
    else
        state = L.ROLL_STATUS_DONE
    end
    if #out > 0 then
        state = state .. " · " .. L.ROLL_STATUS_OUT_N:format(#out)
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
    local fresh = not round or round.closed or now - round.last > ROUND_IDLE_SECONDS
        or round.test ~= (ns.GetTestSession() ~= nil)
    if fresh then
        -- 판 종류는 템 링크를 올린 줄의 말을 따른다(RoundKind). 내가 올린 줄이면 그 템의 내 기록에 부특 표시도.
        local recent = lastItem and now - lastItem.at <= ITEM_LINK_SECONDS and lastItem or nil
        NewRound(recent and recent.link or nil, nil, nil, recent and recent.kind or nil)
        if recent and recent.kind and recent.mine and ns.MarkOffspec then
            ns.MarkOffspec(recent.link, recent.kind == "off", round.test)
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

-- author: 그 줄을 쓴 사람. 판 종류는 내가 쓴 줄에서만 읽는다(코드 검토 뒤: 남의 "부특도 돼요?" 같은 줄로
-- 판이 바뀌지 않게). 같은 템인지는 템 아이디로 본다. 모의 시험: test_raid_rolls.py (chat_kind, same_item)
local function OnGroupChat(text, author)
    local link = ns.ItemLink(text)
    if not link then
        return
    end
    local now = GetTime()
    local mine = type(author) == "string" and ns.MyKey ~= nil and ns.KeyOf(author) == ns.MyKey()
    local kind = mine and RoundKind(text) or nil
    lastItem = { link = link, at = now, kind = kind, mine = mine }
    if round and not round.test then
        if not round.item and now - round.started <= LATE_ITEM_SECONDS then
            round.item = link
            if kind then
                SetKind(kind, true)
            end
            RefreshRolls()
        elseif SameItem(round.item, link) and kind and kind ~= round.kind and #round.rolls == 0 then
            SetKind(kind, true)       -- 같은 템을 다른 종류로 다시 불렀다(아직 아무도 안 굴림)
            RefreshRolls()
        elseif not SameItem(round.item, link) and #round.rolls > 0 then
            round.closed = true       -- 다른 템이 올라왔다: 다음 굴림은 새 판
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

-- MasterLoot.lua(전리품 나누기)와 잇는 곳: 그 템으로 새 판을 시작하고(kind: "main" 주특 또는 "off" 부특),
-- 그 템의 판 승자를 알려 준다.
ns.StartRollRound = function(link, kind)
    -- 시체에 있는 템의 판: 보관과 부특 표시는 받은 사람 줄이 기록될 때 AddLoot가 정한다. 실제 기록의 판이다.
    NewRound(link, nil, nil, kind, { source = "corpse", test = false })
    ShowRolls()
end

-- 판 종류의 기본 승자 규칙(MasterLoot.lua 부르는 글)
ns.RollModeFor = ModeFor

-- LootCount.lua AddLoot와 잇는 곳(2026-12-03): 지금 판이 그 템(아이디)의 판이면 { kind, winner(키) }.
-- 테스트 판과 실제 기록은 섞지 않는다. 모의 시험: tests/LootCount/test_raid_rolls.py (round_for)
ns.RoundFor = function(id, test)
    if not (round and round.item) or ItemIDOf(round.item) ~= id or (round.test == true) ~= (test == true) then
        return nil
    end
    local _, winner = Rank()
    return { kind = round.kind, winner = winner and winner.key or nil }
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
