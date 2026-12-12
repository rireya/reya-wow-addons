-- 획득 기록: 던전·공격대에서 파티원이 가져간 획득 시 귀속 템을 사람별로 센다.
-- 파티 루팅 규칙(착귀 올입, 획귀 저득주, 선입템은 득 아님, 끝나고 무득자 주사위)을 돕는다.
--
-- 기록: 전리품 채팅 줄("누가 주사위에서 이김", "누가 전리품을 획득")을 읽는다. 포에버 던전에서
-- 이 줄이 애드온에 보인다는 것은 ForeverDungeonJournal 기록으로 확인했다. 숨김 값으로 오는 줄은
-- 건드리지 않는다. 템은 획득 시 귀속, 고급 이상, 퀘스트 템이 아닌 것만 센다.
-- 기록 단위: 파티·공격대로 던전에 들어가면 자동으로 새 기록을 시작한다. 같은 던전이라도 초기화된
-- 다른 인스턴스(5인)이거나 4시간이 지나면 새 기록이다. 혼자 도는 던전은 기록하지 않는다.
-- 기록은 저장되어 재접속해도 이어진다.
local ADDON_NAME, ns = ...

local TITLE = "Loot Ledger"           -- 애드온이 직접 그리거나 찍는 이름: 창, 채팅, 툴팁(두 언어 같음)
local LIST_TITLE = TITLE              -- 블리자드가 애드온을 이름으로 늘어놓는 곳: 설정 > 애드온, 단축키 설정
local PREFIX = "|cff33ff99[" .. TITLE .. "]|r "
local MIN_QUALITY = 2                 -- 고급(초록) 이상
local BIND_ON_PICKUP, BIND_ON_EQUIP = 1, 2
local CLASS_RECIPE, CLASS_QUEST = 9, 12
-- 주사위에서 이긴 줄 뒤에 가방에 들어온 줄이 오면 한 템으로 본다. 반대 순서는 이 시간 안에서만 짝짓는다.
local PAIR_SECONDS = 20
local STALE_SECONDS = 4 * 60 * 60
local HISTORY_SIZE = 10
local MESSAGE_BYTES = 240             -- 채팅 한 줄 한도(255바이트)보다 조금 작게

local WIDTH = 416                     -- 2026-11-23 여백 개편 전에는 400(늘어난 폭은 양옆 여백에만 쓴다)
local HEADER_HEIGHT = 64                -- 제목 줄, 기록 이름 줄, 칸 이름 줄(줄 목록은 view.ROWS_TOP부터)
local ROW_HEIGHT = 26                  -- 10명까지의 줄(2026-11-23 여백 개편 전에는 24)
local FOOTER_GAP = 6                  -- 기록이 없을 때 안내 글 위 여백
local MAX_ROWS = 20
local MAX_ICONS = 8                   -- 얻은 템 아이콘 수(넘치면 +N)
local ICON_SIZE = 20
local NAME_WIDTH = 118
local COUNT_WIDTH = 34
-- 줄 배치: 번호 | 이름 | 선입 아이콘 하나(여럿이면 수를 붙이고 툴팁에 목록) | 득 수 | 얻은 템 아이콘 | +N
-- (번호와 이름 칸 자리는 view.ROW_NUM_X 등)
local RESERVE_SIZE = 18
local RESERVE_RIGHT = NAME_WIDTH + 8 + RESERVE_SIZE
local COUNT_X = RESERVE_RIGHT + 4
local ICON_X = COUNT_X + COUNT_WIDTH + 6
-- 게임 주사위 기록이 있는 기록에서는 얻은 템을 입찰 칸과 차비 칸으로 나눈다(칸마다 아이콘 4개).
local COLUMN_SLOTS = 4
local GREED_X = ICON_X + COLUMN_SLOTS * (ICON_SIZE + 3) + 6
local FONT = GameFontNormal:GetFont() or STANDARD_TEXT_FONT
-- 창의 왼쪽 위 모서리 기준. 줄이 늘거나 줄어도 머리 부분은 제자리에 있다.
local DEFAULT_POSITION = { point = "TOPLEFT", relPoint = "CENTER", x = -560, y = 240 }
-- 본 창 개편(2026-11-23, B안): 11명부터 두 칸 격자, 노란 칸, 아래 한 줄, 위쪽 … 메뉴.
-- 새 함수는 이 표의 필드로 둔다(이 파일은 지역 이름이 많아 Lua 5.1 한도 200에 가깝다).
local view = {
    GRID_FROM = 11,                   -- 이 인원부터 격자(10명까지는 지금 줄 모양)
    GRID_ROWS = 20,                   -- 격자 줄 수(두 칸이면 40명). 넘치면 휠로 내린다
    GRID_ROW = 22,                    -- 2026-11-23 여백 개편 전에는 20
    GRID_GAP = 16,                    -- 두 칸 사이(가운데에 가는 세로선, view.columnRule)
    CELL_W = 188,                     -- (창 폭 416 - 양옆 여백 24 - 사이 16) / 2
    -- 칸 하나: 번호 | 이름 | 선입 아이콘 | 득 | 템 아이콘 2개 | +N (자리는 칸 왼쪽 기준). 2026-12-06 사용자 요청
    -- "이름 왼쪽에 번호도 써줘"로 번호 칸을 넣으면서, 이름 폭(68)은 지키고 템 아이콘을 3개에서 2개로 줄였다(나머지는
    -- +N). 2026-12-07 번호를 더 잘 보이게(글 11) 하면서 번호 칸을 왼쪽 여백 쪽으로 넓혔다(전에는 번호 2~16, 이름 18~86).
    -- 이름 폭은 그대로다. 모의 시험: tests/LootCount/test_member_numbers.py (CELL, test_layout_matches_lua)
    CELL_NUM_X = 0,
    CELL_NUM_W = 17,
    CELL_NAME_X = 19,
    CELL_NAME_W = 68,
    CELL_RES_X = 90,
    CELL_COUNT_X = 106,
    CELL_COUNT_W = 28,
    CELL_ICON_X = 140,
    CELL_ICON = 14,
    CELL_ICONS = 2,
    CELL_MORE_W = 16,
    -- 줄(10명까지)의 번호와 이름 칸(줄 왼쪽 기준). 2026-12-07 번호 칸을 왼쪽 여백 쪽으로 넓혔다(전에는 4~20).
    -- 이름 칸은 그대로다(22~122, 오른쪽 끝은 4 + NAME_WIDTH). 모의 시험: test_member_numbers.py (ROW)
    ROW_NUM_X = 0,
    ROW_NUM_W = 20,
    ROW_NAME_X = 22,
    ROW_NAME_W = 100,
    -- 번호 글 색(2026-12-07 사용자 "잘 안 보임": 0.55에서 밝게). 노랑은 0득 칸 표시와 헷갈려서 쓰지 않는다.
    NUMBER_GRAY = 0.85,
    FOOTER_LINE = 34,                 -- 아래 한 줄(위에 구분선, 요약과 [결과 공지]). 여백 개편 전에는 26
    INSET = 12,                       -- 줄·칸·목록과 아래 줄의 양옆 여백(여백 개편 전에는 8)
    ROWS_TOP = HEADER_HEIGHT + 4,     -- 첫 줄 위치: 칸 이름 줄 아래 구분선(HEADER_HEIGHT - 3)에서 7 띄운다
    -- 골팟 화면(3단계, 템 기준): 줄 하나 = 시간 | 아이콘 | 템 | 산 사람 | 그 거래의 골드
    BOARD_ROWS = 18,                  -- 보이는 줄 수(넘치면 휠). 여백 개편 전에는 22줄 × 18
    BOARD_ROW = 22,
    BOARD_TIME_X = 4,
    BOARD_ICON_X = 40,
    BOARD_LINK_X = 58,
    BOARD_LINK_W = 144,               -- 긴 템 이름은 줄여 쓰고(툴팁에 전체) 이름·값 칸을 넓힌다
    BOARD_WHO_X = 206,
    BOARD_WHO_W = 80,                 -- "Minjun Hwang" 2002.ttf 12pt 85px까지 거의
    BOARD_PRICE_X = 290,
    BOARD_PRICE_W = 94,               -- "123,456 (3개)" 86px
    cells = {},
    boardRows = {},
}

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    -- 채팅
    slash = "/lootledger",
    bindingToggle = "Open/close the %s window",
    recordNew = "started a new record",
    recordStart = "recording started",
    recordReset = "instance reset, started a new record",
    recordCleared = "cleared the wins, loot rolls and trades",
    twinsDropped = "Removed %d empty records left by earlier resets.",
    recordGroupFormed = "group formed, started a new record",
    claimsAttached = "Saved reserves added to this record: %d",
    noticeWon = "%s won #%d: %s",
    noticeReserved = "%s got a reserved item: %s |cff8f8f8f(not counted)|r",
    noticeRecipe = "%s got a recipe: %s |cff8f8f8f(not counted)|r",
    noticeNoCount = "%s %s: %s |cff8f8f8f(not counted)|r",
    noticeBoeFilled = "Filled from loot rolls: %s %s |cff8f8f8f(BoE, not counted)|r",
    reasonWord_held = "held",
    reasonWord_manual = "not counted",
    reasonWord_offspec = "off spec",
    reasonWord_all = "everyone round",
    reasonWord_uncalled = "not called",
    reasonWord_grade = "below the count grade",
    reasonWord_boe = "BoE",
    noticeOtherReserve = "|cffffd100(reserved by %s)|r",
    realLootRead = "Also read a real loot line: %s  %s",
    shareTestOnly = "Test mode: shown only in your chat window.",
    shareNoGroup = "Not in a group: shown only in your chat window.",
    shareInCombat = "Please announce after combat.",
    shareNothing = "Nothing to announce in this record.",
    shareNoLootLabel = "No loot",
    shareCountLabel = "%d won",
    shareReservesHead = "[Reserves] ",
    shareGot = "(O)",
    shareNotGot = "(X)",
    shareNoReserves = "No reserves to announce.",
    btnAnnounceReserves = "Announce",
    btnAnnounce = "Announce",
    tipAnnounceCounts = { "Announce", "Posts how many items each player has won", "to party/raid chat, one line per count.",
        "Reserves are not posted. Never during combat." },
    popupReset = "Clear the wins, loot rolls and trades\nof the current record?\nReserves stay.",
    popupDeleteRecord = "Delete this record?\n%s\nThis cannot be undone.",
    popupDeleteNext = "Clear all %d next-run reserves?",
    testNoDelete = "Can't delete during the test (closing the window ends it)",
    nothingToDelete = "Nothing to delete.",
    recordDeleted = "Deleted the record: %s",
    nextClaimsDeleted = "Cleared the next-run reserves.",
    testNoReset = "Can't reset during the test (closing the window ends it)",
    testNoNewRecord = "Can't start a new record during the test (closing the window ends it)",
    pickWhoFirst = "First choose whose reserve it is.",
    settingsInCombat = "Can't open from here during combat. Use /lootledger.",
    positionReset = "Moved the window back to its default position.",
    minimapState = "Minimap button: %s",
    notifyState = "Loot notifications: %s",
    stateShown = "shown",
    stateHidden = "hidden",
    stateOn = "on",
    stateOff = "off",

    -- 템·사람 툴팁과 메뉴
    tipReserved = "Reserved: not counted",
    tipCounts = "Counts as a win",
    tipRecipeNoCount = "Recipe: not counted",
    tipBoe = "Bind on Equip won by roll: shown, not counted",
    tipHeld = "Held: not counted until it is handed out",
    tipHandOutCounts = "When handed out: counts as a win",
    tipHandOutNoCount = "When handed out: not counted",
    tipByHand = " (set by hand)",
    tipNoCount = "Set by hand: not counted",
    tipManualCount = "Set by hand: counts as a win",
    tipOffspec = "Off-spec round: not counted",
    tipOffspecCounts = "Off-spec round: counts as a win",
    tipAll = "Everyone round: not counted",
    tipUncalled = "Not called for main spec: not counted",
    tipLowGrade = "Below the raid count grade (%s): not counted",
    gradeName2 = "Uncommon",
    gradeName3 = "Rare",
    gradeName4 = "Epic",
    tagRecipe = "recipe",
    tagBoe = "BoE",
    tagHeld = "held",
    tagNoCount = "not counted",
    tagOffspec = "off spec",
    menuUnhold = "Stop holding (keep it)",
    menuHold = "Hold it to hand out (not counted)",
    menuCountTitle = "Counts as a win",
    recipe = "Recipe",
    wonByRoll = "won by roll",
    looted = "looted",
    tipItemClick = "Click: counts or not    Right-click: menu",
    tipItemModClick = "Shift+click: link    Ctrl+click: preview",
    menuUnreserve = "Unmark reserved",
    menuReserve = "Mark as reserved (not counted)",
    menuMove = "Move to another player",
    menuDelete = "Delete from record",
    menuAddReserve = "Add reserve",
    menuRemoveMember = "Remove from list",
    noteTitle = "Note",
    reservedBy = "Reserved by %s",
    reserveGot = "Got it: not counted",
    reserveWaiting = "Not dropped yet",
    reserveWord = "Reserve",
    menuRemoveReserve = "Remove reserve",
    tipReserveIcon = "Click: edit in Reserves panel    Right-click: remove",
    reserveListTitle = "%s · %d reserved",
    tipReserveList = "Click: open Reserves panel    Right-click: remove",
    menuRemoveReserveOf = "Remove: %s",
    rowCount = "%d won",
    leftGroup = "left the group",
    reservedTag = "reserved",
    gotIt = "got it",
    notYet = "not yet",
    tipRightClickMenu = "Right-click: count checks, add reserve",
    countCell = "%d",
    badgeReserved = "R",
    badgeRecipe = "Rc",
    badgeBoe = "E",
    badgeHeld = "H",
    badgeNoCount = "X",
    badgeOffspec = "OS",

    -- 창
    tipClose = { "Close", "Esc closes it too." },
    btnReset = "Reset",
    btnDelete = "Delete",
    tipDelete = { "Delete", "Deletes the record you are looking at.", "On Next run, clears all next-run reserves." },
    tipReset = { "Reset", "Clears the wins, loot rolls and trades of the current record.",
        "No new record is started, and reserves stay." },
    btnShare = "Announce",
    tipShare = { "Announce", "Posts win counts, reserves or the rules", "to party/raid chat. Never during combat." },
    menuShareCounts = "Win counts and No loot",
    menuShareClaims = "Reserves",
    reserves = "Reserves",
    tipReserves = { "Reserves", "Write down who reserved which item.", "When that player gets it, it is not counted." },
    btnPayout = "Payout",
    tipPayout = { "Payout", "Splits the gold from this record's trades", "per player and per party." },
    tipMore = { "More", "Start a new record (outside dungeons),", "reset the current record, delete the record shown,", "or open another window." },
    menuResetRecord = "Reset the current record",
    menuNewRecord = "Start a new record",
    menuDeleteRecord = "Delete the record shown",
    menuWindows = "Open window",
    footerSummary = "%d won · |cffffd100%d with no loot|r",
    footerSummaryNone = "%d won · everyone has loot",
    footerNextRun = "%d reserved · |cffffd100%d not yet|r",
    footerNextRunAll = "%d reserved · everyone has one",
    badgeGreed = "G",
    btnModeLoot = "Roll",
    btnModeGold = "Gold",
    tipModeLoot = { "Roll run", "Shows wins, players with no loot (yellow) and reserves." },
    tipModeGold = { "Gold run", "Lists the items: not handed over yet, then sold", "(newest trade first) with the buyer and the gold.",
        "Opens the payout window." },
    btnLootRolls = "Loot",
    tipLootRolls = { "Loot rolls", "Shows the last boss's drops and who picked Need,", "Greed or Pass. Click again to close.",
        "Items the master looter handed out are not listed." },
    colItem = "Item",
    colBuyer = "Buyer",
    colTradeGold = "Gold in that trade",
    goldUnpaid = "unpaid?",
    boardUnsold = "Not handed over yet %d",
    boardSold = "Sold %d (newest first)",
    boardOther = "Other items %d",
    boardBefore = "before auction",
    boardSameTrade = "same trade",
    boardPaidElsewhere = "paid separately",
    boardBundle = "%s (%d)",
    boardEmpty = "No items in this record yet.",
    boardTipBuyer = "%s: holds %d items · paid %s",
    boardTipBefore = "Still with you (before auction)",
    boardTipClicks = "Shift+click: link    Right-click: menu",
    footerGold = "Got %s · each %s",
    footerGoldNoShare = "Got %s",
    newerRecord = "Newer record",
    earlierRecord = "Earlier record",
    keepsUpTo = "Keeps up to %d records.",
    emptyRecord = "No record yet.\nIt starts by itself when your group enters a dungeon.",
    noRecord = "No record",
    colNumber = "No.",
    colName = "Name",
    colReserve = "Res.",
    colItems = "Items",
    colNeed = "Need",
    colGreed = "Greed",
    tipSort = { "Sort", "Click to sort by this column.", "Click again to reverse." },
    hintEmpty = "Try it: /lootledger test  ·  Commands: /lootledger help",
    beforeDungeon = "Before entering a dungeon",
    wonTotal = "%d won",
    reserveCount = "%d reserved",
    testTag = "Test",
    hintTest = "Test mode: click around freely  ·  closing the window ends it",
    earlierRecordN = "Earlier record %d/%d",
    earlierShort = "Earlier %d",
    pickRecordTitle = "Records",
    tipPickRecord = { "Records", "Click to open the record list.", "Pick Next run, This run or an earlier record." },
    testNoPick = "Can't switch records during the test (closing the window ends it)",
    noLoot = "No loot",
    noLootN = "No loot (%d)",
    noMembers = "No group members seen yet.",
    none = "none",

    -- 선입 칸
    thisRun = "This run",
    nextRun = "Next run  ·  added at a new record or dungeon entry",
    nextRunTitle = "Next run",
    noReserve = "No reserve",
    noReserveN = "No reserve (%d)",
    pickWhoTitle = "Whose reserve is it?",
    tipReserveRowLink = "Click: edit    Shift+click: link in chat    X: remove",
    tipReserveRow = "Click: edit    X: remove",
    closeReserves = "Close Reserves panel",
    tipShareReserves = { "Announce", "Posts the saved reserves to party/raid chat,", "one line per player.",
        "Never posts during combat." },
    whoText = "Who",
    tipWho = { "Choose player", "Pick from this record and your current group." },
    boxPlaceholder = "Item link or note",
    btnAdd = "Add",
    btnSave = "Save",
    tipAdd = { "Add", "Saves it as the chosen player's reserve.", "Pressing Enter in the box works too." },
    reserveHelp = "Click the box, then Shift+click an item in\nthe journal, AtlasLoot or chat to link it.\n"
        .. "No link? Type a note and press Enter.",
    noReserves = "No reserves yet.",
    reserveFooter = "When that player gets the reserved item,\nit is marked reserved and not counted.",
    clickToChoose = "Click to choose",
    moreN = "+%d more",

    -- 테스트. testNames는 TEST_MEMBERS 순서, testLootNames는 1·2번이 전리품 줄에 쓰는 이름(첫 낱말이 같아야 한다).
    testNames = { "Mandu", "Jiho", "Cloud", "Wind", "Sky", "Starlight", "Moonlight", "Dawn", "Sunset", "Dew",
        "Frost", "Flame", "Steel", "Shadow", "Tree", "Rock", "Thunder", "Sunbeam", "Snowflake",
        "Salt", "Pepper", "Kimbap", "Ramen", "Pumpkin", "Tangerine", "Plum", "Cherry", "Barley", "Millet",
        "Kaya", "Brin", "Tovi", "Lune", "Mira", "Odo", "Pell", "Quin", "Rae", "Sol" },
    testLootNames = { "Mandu Galbi", "Jiho-Azshara" },
    testRaid = "Test raid",
    testDungeon = "Test dungeon",
    testNote = "Tier bracers (a note with no link)",
    testMade = "Test: made and read %d loot lines.",
    testRaidMarks = "Raid examples: every item is one you handed out after a main spec call. One of yours is held (H),"
        .. " one of %s's is off spec (OS), %s's is an everyone round (dim), %s's was never called (dim),"
        .. " and %s's was never called but set to count by hand.",
    testNoItems = "No items in your gear or bags to test with.",
    testParseOk = "|cff40ff40Line reading: all OK|r",
    testParseFailed = "|cffff4040Line reading: %d failed|r  (please report the lines below)",
    testBroken = "|cffff4040Could not build a line from %s|r  (please report this)",
    alreadyReserved = "Already reserved: %s (%s)",
    moreThanOneReserve = "%s now has %d reserves (the usual rule is one each).",
    testCounts = "%d won  ·  %d auto-reserved",
    testPairs = "%d paired  ·  %d not counted",
    testExample = "Sample notice: %s",
    testNoBop = "No BoP items in gear or bags, so the win sample is empty.",
    testReserves = "Sample reserves: %d  (open with the [Reserves] button)",
    testEnds = "Closing the window ends the test.",
    testRealToo = "Anything you loot during the test is read too.",

    -- 미니맵 버튼
    noRecordYet = "No record yet.",
    minimapClick = "Click: open/close window",
    minimapRightClick = "Right-click: Reserves panel",

    -- 설정 화면
    keyBindings = "Key Bindings",
    addOns = "AddOns",
    aboutText = "Counts the bind-on-pickup items each group member gets in dungeons and raids.\n"
        .. "Write down reserved items, and they are not counted when that player gets them.",
    btnOpenWindow = "Open window",
    btnOpenReserves = "Open Reserves",
    btnTestParty = "Test (5-man)",
    btnTestRaid = "Test (raid)",
    optionsTitle = "Options",
    notifyOption = "Loot notifications",
    notifyOptionNote = "When someone gets a BoP item, your chat shows 'Name won #1: [item]'.",
    minimapOption = "Minimap button",
    minimapOptionNote = "Click: open/close window  ·  Right-click: Reserves panel",
    btnResetPosition = "Reset window position",
    commandsTitle = "Commands",
    settingsCmdHelp = "Open/close the window\nOpen the Reserves panel (item links or notes)\n"
        .. "Post win counts and No loot to party/raid chat\nKeep the current record as an earlier one and start over\n"
        .. "Turn BoP loot notifications on/off\nTest the window and loot-line reading without a dungeon\n"
        .. "Test as a 20-player raid",
    settingsKeys = "Set a key binding under %s.",

    -- 명령어 안내
    cmdToggle = "/lootledger",
    cmdShare = "/lootledger share",
    cmdReset = "/lootledger reset",
    cmdClaim = "/lootledger reserve",
    cmdNotify = "/lootledger notify",
    cmdMinimap = "/lootledger minimap",
    cmdTest = "/lootledger test",
    cmdTestRaid = "/lootledger test raid",
    helpToggle = "Open/close the window",
    helpShare = "Post win counts and No loot to chat",
    helpReset = "Keep this record as an earlier one, start over",
    helpClaim = "Open the Reserves panel (links or notes)",
    helpNotify = "Turn BoP loot notices on/off (now: %s)",
    helpMinimap = "Show/hide the minimap button",
    helpTest = "Test the window and line reading, no dungeon",
    helpTestRaid = "Test as a 20-player raid",
    helpKeys = "Key binding: %s",
    helpSettings = "Settings: Options > AddOns > %s",
}
local KO = {
    -- 채팅
    slash = "/득",
    bindingToggle = "%s 창 열기/닫기",
    recordNew = "새 기록을 시작합니다",
    recordStart = "기록을 시작합니다",
    recordReset = "초기화되어 새로 시작합니다",
    recordCleared = "득, 전리품 주사위, 거래를 지웠습니다",
    twinsDropped = "예전 초기화로 생긴 빈 기록 %d개를 지웠습니다.",
    recordGroupFormed = "그룹이 모여 새 판을 시작합니다",
    claimsAttached = "적어 둔 선입 %d건을 이번 기록에 붙였습니다.",
    noticeWon = "%s %d득: %s",
    noticeReserved = "%s 선입: %s |cff8f8f8f(득 아님)|r",
    noticeRecipe = "%s 도안: %s |cff8f8f8f(득 아님)|r",
    noticeNoCount = "%s %s: %s |cff8f8f8f(득 아님)|r",
    noticeBoeFilled = "전리품 주사위 기록에서 채움: %s %s |cff8f8f8f(착귀, 득 아님)|r",
    reasonWord_held = "보관",
    reasonWord_manual = "득 뺌",
    reasonWord_offspec = "부특",
    reasonWord_all = "전원 판",
    reasonWord_uncalled = "부른 판 없음",
    reasonWord_grade = "득 등급 아래",
    reasonWord_boe = "착귀",
    noticeOtherReserve = "|cffffd100(%s 선입 템)|r",
    realLootRead = "실제 전리품 줄도 읽었습니다: %s  %s",
    shareTestOnly = "테스트라서 내 채팅창에만 보여 줍니다.",
    shareNoGroup = "그룹이 아니어서 내 채팅창에만 보여 줍니다.",
    shareInCombat = "전투가 끝난 뒤에 공지해 주세요.",
    shareNothing = "공지할 기록이 없습니다.",
    shareNoLootLabel = "무득",
    shareCountLabel = "%d득",
    shareReservesHead = "[선입] ",
    shareGot = "(O)",
    shareNotGot = "(X)",
    shareNoReserves = "공지할 선입이 없습니다.",
    btnAnnounceReserves = "선입 공지",
    btnAnnounce = "결과 공지",
    tipAnnounceCounts = { "결과 공지", "누가 몇 득인지 파티·공격대 채팅에", "득 수마다 한 줄씩 올립니다.",
        "선입은 올리지 않고, 전투 중에는 올리지 않습니다." },
    popupReset = "지금 기록의 득, 전리품 주사위, 거래를\n모두 지울까요?\n선입은 그대로 둡니다.",
    popupDeleteRecord = "이 기록을 지울까요?\n%s\n되돌릴 수 없습니다.",
    popupDeleteNext = "다음 판 선입 %d건을 모두 지울까요?",
    testNoDelete = "테스트 중에는 지울 수 없습니다 (창을 닫으면 테스트가 끝남)",
    nothingToDelete = "지울 기록이 없습니다.",
    recordDeleted = "기록을 지웠습니다: %s",
    nextClaimsDeleted = "다음 판 선입을 모두 지웠습니다.",
    testNoReset = "테스트 중에는 초기화할 수 없습니다 (창을 닫으면 테스트가 끝남)",
    testNoNewRecord = "테스트 중에는 새 판을 시작할 수 없습니다 (창을 닫으면 테스트가 끝남)",
    pickWhoFirst = "누구의 선입인지 먼저 골라 주세요.",
    settingsInCombat = "전투 중에는 여기서 열 수 없습니다. /득 으로 열어 주세요.",
    positionReset = "창을 처음 자리로 옮겼습니다.",
    minimapState = "미니맵 버튼: %s",
    notifyState = "획득 알림: %s",
    stateShown = "보임",
    stateHidden = "숨김",
    stateOn = "켬",
    stateOff = "끔",

    -- 템·사람 툴팁과 메뉴
    tipReserved = "선입: 득에서 뺌",
    tipCounts = "득으로 셈",
    tipRecipeNoCount = "도안: 득으로 안 셈",
    tipBoe = "주사위로 이긴 착귀: 표시만, 득으로 안 셈",
    tipHeld = "보관: 나눌 때까지 득에서 뺌",
    tipHandOutCounts = "넘기면 1득",
    tipHandOutNoCount = "넘기면 0득",
    tipByHand = " (손으로 정함)",
    tipNoCount = "손으로 0득으로 정함",
    tipManualCount = "손으로 1득으로 정함",
    tipOffspec = "부특 판: 득으로 안 셈",
    tipOffspecCounts = "부특 판: 1득으로 셈",
    tipAll = "전원 판: 득으로 안 셈",
    tipUncalled = "주특으로 부르지 않음: 득으로 안 셈",
    tipLowGrade = "공격대 득 등급(%s)보다 낮음: 득으로 안 셈",
    gradeName2 = "고급",
    gradeName3 = "희귀",
    gradeName4 = "영웅",
    tagRecipe = "도안",
    tagBoe = "착귀",
    tagHeld = "보관",
    tagNoCount = "득 뺌",
    tagOffspec = "부특",
    menuUnhold = "보관 풀기 (내 몫으로 둠)",
    menuHold = "나눌 템으로 보관 (득에서 뺌)",
    menuCountTitle = "1득으로 셀 템",
    recipe = "도안",
    wonByRoll = "주사위로 획득",
    looted = "획득",
    tipItemClick = "클릭: 1득·0득 바꾸기    우클릭: 메뉴",
    tipItemModClick = "Shift+클릭: 링크    Ctrl+클릭: 미리보기",
    menuUnreserve = "선입 해제",
    menuReserve = "선입으로 표시 (득에서 뺌)",
    menuMove = "다른 사람에게 옮기기",
    menuDelete = "기록에서 지우기",
    menuAddReserve = "선입 적기",
    menuRemoveMember = "목록에서 빼기",
    noteTitle = "메모",
    reservedBy = "선입: %s",
    reserveGot = "얻음: 득에서 뺐습니다",
    reserveWaiting = "아직 안 나왔습니다",
    reserveWord = "선입",
    menuRemoveReserve = "선입 지우기",
    tipReserveIcon = "클릭: 선입 칸에서 고치기    우클릭: 지우기",
    reserveListTitle = "%s 선입 %d건",
    tipReserveList = "클릭: 선입 칸 열기    우클릭: 지우기",
    menuRemoveReserveOf = "지우기: %s",
    rowCount = "%d득",
    leftGroup = "그룹에 없음",
    reservedTag = "선입",
    gotIt = "얻음",
    notYet = "아직",
    tipRightClickMenu = "우클릭: 템마다 1득 체크, 선입 적기",
    countCell = "%d득",
    badgeReserved = "선",
    badgeRecipe = "도",
    badgeBoe = "착",
    badgeHeld = "보",
    badgeNoCount = "빼",
    badgeOffspec = "부",

    -- 창
    tipClose = { "닫기", "ESC로도 닫힙니다." },
    btnReset = "초기화",
    btnDelete = "삭제",
    tipDelete = { "삭제", "보고 있는 기록을 지웁니다.", "다음 판에서는 다음 판 선입을 모두 지웁니다." },
    tipReset = { "초기화", "지금 기록의 득, 전리품 주사위, 거래를 지웁니다.",
        "새 기록은 만들지 않고, 선입은 그대로 둡니다." },
    btnShare = "공지",
    tipShare = { "공지", "득 현황, 선입, 룰을 파티·공격대 채팅에 올립니다.", "전투 중에는 올리지 않습니다." },
    menuShareCounts = "득 수와 무득자",
    menuShareClaims = "선입",
    reserves = "선입",
    tipReserves = { "선입", "누가 어떤 템을 선입했는지 적어 둡니다.", "그 사람이 그 템을 얻으면 자동으로 득에서 뺍니다." },
    btnPayout = "정산",
    tipPayout = { "정산", "이 기록 사람들과 한 거래로", "1인당·파티당 골드를 셈합니다." },
    tipMore = { "더 보기", "새 판 시작(던전 밖), 지금 기록 초기화,", "보는 기록 삭제, 다른 창 열기" },
    menuResetRecord = "지금 기록 초기화",
    menuNewRecord = "새 판 시작",
    menuDeleteRecord = "보는 기록 삭제",
    menuWindows = "창 열기",
    footerSummary = "득 %d개 · |cffffd100무득 %d명|r",
    footerSummaryNone = "득 %d개 · 무득 없음",
    footerNextRun = "선입 %d건 · |cffffd100아직 안 적은 사람 %d명|r",
    footerNextRunAll = "선입 %d건 · 모두 적음",
    badgeGreed = "차",
    btnModeLoot = "주팟",
    btnModeGold = "골팟",
    tipModeLoot = { "주팟 화면", "득 수, 무득자(노란 칸), 선입을 보여 줍니다." },
    tipModeGold = { "골팟 화면", "템을 아직 안 넘긴 템, 판 템(최근 거래부터) 순서로", "산 사람과 골드와 함께 보여 줍니다.",
        "정산 창을 엽니다." },
    btnLootRolls = "전리품",
    tipLootRolls = { "전리품 주사위", "마지막 넴드에서 나온 템과 누가 입찰·차비·포기를", "눌렀는지 봅니다. 다시 누르면 닫습니다.",
        "공장이 나눠 준 템은 나오지 않습니다." },
    colItem = "템",
    colBuyer = "산 사람",
    colTradeGold = "그 거래의 골드",
    goldUnpaid = "미납?",
    boardUnsold = "아직 안 넘긴 템 %d",
    boardSold = "판 템 %d (최근 것부터)",
    boardOther = "그 밖의 템 %d",
    boardBefore = "경매 전",
    boardSameTrade = "같은 거래",
    boardPaidElsewhere = "따로 냄",
    boardBundle = "%s (%d개)",
    boardEmpty = "이 기록에 아직 템이 없습니다.",
    boardTipBuyer = "%s: 가진 템 %d개 · 낸 골드 %s",
    boardTipBefore = "아직 공장이 가지고 있음 (경매 전)",
    boardTipClicks = "Shift+클릭: 링크    우클릭: 메뉴",
    footerGold = "받음 %s · 1인당 %s",
    footerGoldNoShare = "받음 %s",
    newerRecord = "더 최근 기록",
    earlierRecord = "이전 기록",
    keepsUpTo = "최대 %d개까지 보관합니다.",
    emptyRecord = "아직 기록이 없습니다.\n파티·공격대로 던전에 들어가면 자동으로 시작합니다.",
    noRecord = "기록 없음",
    colNumber = "번호",
    colName = "이름",
    colReserve = "선입",
    colItems = "획득",
    colNeed = "입찰",
    colGreed = "차비",
    tipSort = { "정렬", "누르면 이 칸 순서로 정렬합니다.", "다시 누르면 거꾸로 정렬합니다." },
    hintEmpty = "시험해 보기: /득 테스트  ·  명령어: /득 도움",
    beforeDungeon = "던전 들어가기 전",
    wonTotal = "득 %d개",
    reserveCount = "선입 %d건",
    testTag = "테스트",
    hintTest = "테스트 중: 마음껏 눌러 보세요  ·  창을 닫으면 끝납니다",
    earlierRecordN = "이전 기록 %d/%d",
    earlierShort = "이전 %d",
    pickRecordTitle = "기록 목록",
    tipPickRecord = { "기록 목록", "누르면 기록 목록이 열립니다.", "다음 판 · 이번 판 · 이전 기록 중에서 고릅니다." },
    testNoPick = "테스트 중에는 다른 기록을 볼 수 없습니다 (창을 닫으면 테스트가 끝남)",
    noLoot = "무득자",
    noLootN = "무득자 %d명",
    noMembers = "아직 파티원 정보가 없습니다.",
    none = "없음",

    -- 선입 칸
    thisRun = "이번 판",
    nextRun = "다음 판  ·  새 판이나 던전 입장 때 붙습니다",
    nextRunTitle = "다음 판",
    noReserve = "선입 없음",
    noReserveN = "선입 없음 %d명",
    pickWhoTitle = "누구의 선입인가요?",
    tipReserveRowLink = "클릭: 고치기    Shift+클릭: 채팅에 링크    X: 지우기",
    tipReserveRow = "클릭: 고치기    X: 지우기",
    closeReserves = "선입 칸 닫기",
    tipShareReserves = { "선입 공지", "적어 둔 선입을 파티·공격대 채팅에", "한 사람에 한 줄씩 올립니다.",
        "전투 중에는 올리지 않습니다." },
    whoText = "누구",
    tipWho = { "사람 고르기", "이 기록의 사람과 지금 그룹원 중에서 고릅니다." },
    boxPlaceholder = "템 링크 또는 메모",
    btnAdd = "추가",
    btnSave = "저장",
    tipAdd = { "추가", "고른 사람의 선입으로 적습니다.", "입력란에서 Enter를 눌러도 됩니다." },
    reserveHelp = "입력란을 누른 뒤 도감·아틀라스·채팅의 템을\nShift+클릭하면 링크가 들어갑니다.\n"
        .. "링크가 없으면 메모를 적고 Enter를 누르세요.",
    noReserves = "아직 적은 선입이 없습니다.",
    reserveFooter = "그 사람이 선입 템을 얻으면 자동으로\n선입 표시되어 득에서 빠집니다.",
    clickToChoose = "눌러서 고르기",
    moreN = "외 %d건",

    -- 테스트
    testNames = { "만두", "Jiho", "구름", "바람", "하늘", "별빛", "달빛", "새벽", "노을", "이슬",
        "서리", "불꽃", "강철", "그림자", "나무", "바위", "번개", "햇살", "눈꽃",
        "소금", "후추", "김밥", "라면", "호박", "감귤", "자두", "앵두", "보리", "율무",
        "Kaya", "Brin", "Tovi", "Lune", "Mira", "Odo", "Pell", "Quin", "Rae", "Sol" },
    testLootNames = { "만두 갈비", "Jiho-아즈샤라" },
    testRaid = "테스트 공격대",
    testDungeon = "테스트 던전",
    testNote = "대장 손목 (링크 없이 메모로 적은 예)",
    testMade = "테스트: 전리품 줄 %d개를 만들어 읽었습니다.",
    testRaidMarks = "공격대 예시: 모든 템을 내가 나누고 주특으로 부른 것으로 칩니다. 내 템 하나는 보관(보),"
        .. " %s의 템 하나는 부특 판(부), %s의 템은 전원 판(흐림), %s의 템은 부르지 않음(흐림),"
        .. " %s의 템은 부르지 않았지만 손으로 1득(밝음).",
    testNoItems = "장비·가방에 시험할 템이 없습니다.",
    testParseOk = "|cff40ff40줄 읽기: 모두 성공|r",
    testParseFailed = "|cffff4040줄 읽기: %d개 실패|r  (아래 줄을 알려 주세요)",
    testBroken = "|cffff4040%s 문구로 줄을 만들지 못했습니다|r  (알려 주세요)",
    alreadyReserved = "이미 선입된 템입니다: %s (%s)",
    moreThanOneReserve = "%s님의 선입이 %d개가 됐습니다 (기본은 1인 1개).",
    testCounts = "득 %d개  ·  자동 선입 %d개",
    testPairs = "짝 맞춤 %d개  ·  득 대상 아님 %d개",
    testExample = "알림 예시: %s",
    testNoBop = "장비·가방에 획귀 템이 없어서 득 예시는 비어 있습니다.",
    testReserves = "선입 예시 %d건: 창 위 [선입] 버튼으로 보기",
    testEnds = "창을 닫으면 테스트가 끝납니다.",
    testRealToo = "테스트 중에 무언가 주우면 그 줄도 읽어 봅니다.",

    -- 미니맵 버튼
    noRecordYet = "아직 기록이 없습니다.",
    minimapClick = "클릭: 창 열기·닫기",
    minimapRightClick = "오른쪽 클릭: 선입 칸",

    -- 설정 화면
    keyBindings = "단축키 설정",
    addOns = "애드온",
    aboutText = "던전·공격대에서 파티원이 가져간 획득 시 귀속 템을 사람별로 셉니다.\n"
        .. "선입 템을 적어 두면, 그 사람이 얻을 때 자동으로 득에서 뺍니다.",
    btnOpenWindow = "창 열기",
    btnOpenReserves = "선입 칸 열기",
    btnTestParty = "테스트 (5인)",
    btnTestRaid = "테스트 (공격대)",
    optionsTitle = "설정",
    notifyOption = "획득 알림",
    notifyOptionNote = "누가 획귀 템을 받으면 내 채팅창에 'OO 1득: [템]'으로 알려 줍니다.",
    minimapOption = "미니맵 버튼",
    minimapOptionNote = "클릭: 창 열기·닫기  ·  오른쪽 클릭: 선입 칸",
    btnResetPosition = "창 위치 처음으로",
    commandsTitle = "명령어",
    settingsCmdHelp = "창 열기·닫기\n선입 칸 열기 (템 링크나 메모로 적기)\n득 수와 무득자를 파티·공격대 채팅에 올리기\n"
        .. "지금 기록을 보관하고 새로 시작\n획귀 템 알림 켜기·끄기\n던전 없이 화면과 줄 읽기 시험\n20명 공격대로 시험",
    settingsKeys = "단축키는 %s 에서 정할 수 있습니다.",

    -- 명령어 안내
    cmdToggle = "/득",
    cmdShare = "/득 공지",
    cmdReset = "/득 초기화",
    cmdClaim = "/득 선입",
    cmdNotify = "/득 알림",
    cmdMinimap = "/득 미니맵",
    cmdTest = "/득 테스트",
    cmdTestRaid = "/득 테스트 공격대",
    helpToggle = "창 열기·닫기",
    helpShare = "득 수와 무득자를 채팅에 올리기",
    helpReset = "지금 기록을 보관하고 새로 시작",
    helpClaim = "선입 칸 열기 (템 링크나 메모로 적기)",
    helpNotify = "획귀 템 알림 켜기·끄기 (지금: %s)",
    helpMinimap = "미니맵 버튼 보이기·숨기기",
    helpTest = "던전 없이 화면과 줄 읽기 시험",
    helpTestRaid = "20명 공격대로 시험",
    helpKeys = "단축키: %s",
    helpSettings = "설정 화면: 설정 > 애드온 > %s",
}
local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })

BINDING_HEADER_LOOTCOUNT = LIST_TITLE
BINDING_NAME_LOOTCOUNT_TOGGLE = string.format(L.bindingToggle, TITLE)

local db
local patterns
local viewIndex = 0                   -- -1: 다음 판(다음 판 선입), 0: 지금 기록, 1 이상: 이전 기록
local scrollOffset = 0
local copyCheckPending = false        -- 던전에 들어온 뒤 처음 보는 몹으로 인스턴스를 확인할 차례
local frame
local lastList                        -- 마지막으로 그린 줄 목록
local heldOrder                       -- 손으로 고친 뒤 줄 순서를 붙잡아 둔다(창에서 마우스가 나가면 풀림)
local testSession                     -- /득 테스트 중인 연습용 기록(저장하지 않음, 창을 닫으면 사라짐)
local claimWho                        -- 선입 칸에서 고른 사람 { key, name, class }
local claimUI = {}                    -- 선입 칸의 부품들
local Refresh = function() end
local RefreshClaims = function() end
local ToggleClaims = function() end

local GetItemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant
local SendChat = C_ChatInfo and C_ChatInfo.SendChatMessage or SendChatMessage

local function Say(text)
    print(PREFIX .. text)
end

local function Plain(value)
    if issecretvalue(value) then
        return nil
    end
    return value
end

-- 링크·색 코드와 서버 이름을 뗀 이름.
local function Short(name)
    name = Plain(name)
    if type(name) ~= "string" then
        return nil
    end
    name = name:match("|h%[?(.-)%]?|h") or name
    name = name:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("%-.*$", "")
    if name == "" or name == UNKNOWNOBJECT or name == UNKNOWN then
        return nil
    end
    return name
end

-- 포에버 이름은 전리품 줄에 "이름 성"으로 오기도 한다("만두 갈비"). 첫 단어로 같은 사람을 묶는다.
local function KeyOf(name)
    name = Short(name)
    return name and (name:match("^(%S+)") or name)
end

-------------------------------------------------------------------------------
-- 전리품 줄 해석. 게임의 형식 문자열을 패턴으로 바꾼다(순서 바뀐 %1$s 형식도 처리).
-- ForeverDungeonJournal의 MakePattern과 같은 방식이다.
-------------------------------------------------------------------------------
-- 이 클라이언트의 주사위 문구(LOOT_ROLL_*)는 앞에 전리품 기록 링크 "|HlootHistory:%d|h[전리품]|h: "가
-- 붙어 인자가 하나 더 있다(기록 번호, 2026-11-17 BugGrabber에 남은 문구로 확인). 그 인자의 번호를
-- 돌려준다(없으면 nil). Match는 그 인자를 빼고 돌려주고, FormatLine은 그 자리에 0을 끼워 넣는다.
local function HistorySlot(format)
    local start = type(format) == "string" and format:find("|HlootHistory:%", 1, true)
    if not start then
        return nil
    end
    local position = format:match("^%%(%d)%$", start + 14)
    if position then
        return tonumber(position)
    end
    local slot = 1
    for _ in format:sub(1, start - 1):gmatch("%%[sd]") do
        slot = slot + 1
    end
    return slot
end

local function MakePattern(format)
    if type(format) ~= "string" or format == "" then
        return nil
    end
    local out, order, index = {}, {}, 1
    while index <= #format do
        local char = format:sub(index, index)
        if char == "%" then
            local position, conversion = format:match("^%%(%d)%$([sd])", index)
            local skip = 4
            if not conversion then
                conversion = format:match("^%%([sd])", index)
                skip = 2
            end
            if conversion then
                table.insert(order, tonumber(position) or (#order + 1))
                table.insert(out, conversion == "d" and "([%d%.,]+)" or "(.-)")
                index = index + skip
            else
                table.insert(out, "%%")
                index = index + (format:sub(index + 1, index + 1) == "%" and 2 or 1)
            end
        elseif char:find("[%(%)%.%+%-%*%?%[%]%^%$]") then
            table.insert(out, "%" .. char)
            index = index + 1
        else
            table.insert(out, char)
            index = index + 1
        end
    end
    return { pattern = "^" .. table.concat(out) .. "$", order = order, history = HistorySlot(format) }
end

-- 순서는 ForeverDungeonJournal과 같다(주사위 줄 먼저). isSelf: 이름 자리가 없는 내 줄.
-- via: 주사위에서 이긴 줄(won)인지 가방에 들어온 줄(loot)인지.
local function BuildPatterns()
    if patterns then
        return
    end
    patterns = {}
    local function Add(format, isSelf, via)
        local pattern = MakePattern(format)
        if pattern then
            pattern.self, pattern.via = isSelf, via
            table.insert(patterns, pattern)
        end
    end
    Add(LOOT_ROLL_YOU_WON, true, "won")
    Add(LOOT_ROLL_WON, false, "won")
    Add(LOOT_ITEM_SELF_MULTIPLE, true, "loot")
    Add(LOOT_ITEM_SELF, true, "loot")
    Add(LOOT_ITEM_MULTIPLE, false, "loot")
    Add(LOOT_ITEM, false, "loot")
end

local function Match(pattern, text)
    local captures = { text:match(pattern.pattern) }
    if #captures == 0 then
        return nil
    end
    local args = {}
    for index, position in ipairs(pattern.order) do
        args[position] = captures[index]
    end
    if pattern.history then
        table.remove(args, pattern.history)   -- 전리품 기록 번호는 빼고 돌려준다
    end
    return args
end

-- 게임 문구로 테스트 줄을 만든다. 전리품 기록 번호 자리에는 0을 끼워 넣는다. 인자가 맞지 않으면 nil.
local function FormatLine(format, ...)
    if type(format) ~= "string" then
        return nil
    end
    local args = { ... }
    local slot = HistorySlot(format)
    if slot then
        table.insert(args, slot, 0)
    end
    local ok, text = pcall(string.format, format, unpack(args))
    return ok and text or nil
end

-------------------------------------------------------------------------------
-- 기록
-------------------------------------------------------------------------------
local function InstanceInfo()
    local inInstance, instanceType = IsInInstance()
    if not inInstance or (instanceType ~= "party" and instanceType ~= "raid") then
        return nil
    end
    local name, _, _, _, _, _, _, mapID = GetInstanceInfo()
    return mapID, name, instanceType
end

local function GroupUnits()
    local units = {}
    if IsInRaid() then
        for index = 1, GetNumGroupMembers() do
            table.insert(units, "raid" .. index)
        end
    else
        table.insert(units, "player")
        for index = 1, GetNumSubgroupMembers() do
            table.insert(units, "party" .. index)
        end
    end
    return units
end

local function ClassColor(class)
    if not class then
        return nil
    end
    if C_ClassColor and C_ClassColor.GetClassColor then
        return C_ClassColor.GetClassColor(class)
    end
    return RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
end

local function ColoredName(member, key)
    local name = member and member.name or key or "?"
    local color = member and ClassColor(member.class)
    return color and color:WrapTextInColorCode(name) or name
end

-- 가장 긴 이름을 표시 이름으로 쓴다("만두"보다 "만두 갈비").
local function NoteName(member, name)
    name = Short(name)
    if name and (not member.name or #name > #member.name) then
        member.name = name
    end
end

local function MemberOf(session, key)
    local member = session.members[key]
    if not member then
        member = {}
        session.members[key] = member
    end
    return member
end

-- 게임에서 확인하지 않은 값이 실제로 읽히는지 나중에 저장 파일로 볼 수 있게 센다(docs/forever-api.md 규칙).
function view.CountRead(name, value)
    if not db then
        return
    end
    local state = issecretvalue and issecretvalue(value) and "secret" or value == nil and "empty" or "plain"
    local key = name .. "." .. state
    db.reads = db.reads or {}
    db.reads[key] = (db.reads[key] or 0) + 1
end

-- 일이 몇 번 있었는지 센다(저장 파일 reads에서 본다). 게임에서 돌려 보지 않은 갈래가 실제로 도는지 보려는 것이다.
function view.CountEvent(name)
    if db then
        db.reads = db.reads or {}
        db.reads[name] = (db.reads[name] or 0) + 1
    end
end

-- 파티 순서 자리(본 창 기본 정렬, 2026-12-06 사용자 요청 "정렬 기본을 파티 순서와 맞춰줘"): 5인은 GroupUnits
-- 차례(나, 파티1~4). 공격대는 공격대 창처럼 파티(1~8) 차례로, 같은 파티 안은 공격대 번호 차례(파티 x 100 + 번호).
-- 파티 번호는 GetRaidRosterInfo의 셋째 값이다(EllesmereUI가 포에버에서 쓴다). 못 읽으면 GroupUnits 차례.
-- 게임에서 확인하지 않은 값이라 읽힌 횟수를 센다(LootCountDB.reads["raidGroup.plain|secret|empty"]).
-- 모의 시험: tests/LootCount/test_member_sort.py (roster_slot)
function view.RosterSlot(unit, position)
    local index = tonumber(unit:match("^raid(%d+)$"))
    if index and GetRaidRosterInfo then
        local _, _, subgroup = GetRaidRosterInfo(index)
        view.CountRead("raidGroup", subgroup)
        subgroup = Plain(subgroup)
        if type(subgroup) == "number" then
            return subgroup * 100 + index
        end
    end
    return position
end

-- 사람 번호(2026-12-07 사용자 요청 "항상 숫자는 파티 기준 숫자여야되. (득 순서로 해도)"): 지금 그룹의 자리 번호.
-- seats는 그룹 차례로 놓인 { key, slot } 목록이다(slot: view.RosterSlot 값, 파티 = slot / 100 내림, 0이면 파티 없음).
-- 파티가 있으면 (파티 - 1) x 5 + 파티 안 차례(룰북의 "/주사위 N"과 같다, 덜 찬 파티는 번호가 건너뛴다), 없으면
-- (5인, 테스트) 차례다. key가 없는 자리(이름 못 읽음)도 센다. 돌려주는 값: 키 -> 번호.
-- 공격대에서 파티 번호를 못 읽은 자리가 있으면 PresentKeys가 이 함수를 부르지 않는다(번호를 비운다).
-- 설계: docs/LootCount/plans/2026-12-07-member-numbers-design.md, 모의 시험: test_member_numbers.py (seat_numbers)
function view.SeatNumbers(seats)
    local numbers, filled = {}, {}
    for _, seat in ipairs(seats) do
        local group = math.floor(seat.slot / 100)
        filled[group] = (filled[group] or 0) + 1
        if seat.key then
            numbers[seat.key] = group > 0 and (group - 1) * 5 + filled[group] or filled[group]
        end
    end
    return numbers
end

-- 유닛의 "이름 성". 포에버 UnitName은 성을 두 번째 값(원래 서버 자리)에 준다. 전에는 첫 값만 적어서, 아직 템을
-- 안 먹은 사람은 툴팁에도 이름만 나왔다(2026-12-08 "마우스 올리면 풀 닉네임"). 성이 비밀 값이면 이름만 쓴다.
-- 모의 시험: tests/LootCount/test_member_sort.py (unit_full_name)
function view.UnitFullName(unit)
    local name, surname = UnitName(unit)
    if issecretvalue(name) or type(name) ~= "string" then
        return name
    end
    if not issecretvalue(surname) and type(surname) == "string" and surname ~= "" then
        return name .. " " .. surname
    end
    return name
end

local function UpdateRoster(session)
    for position, unit in ipairs(GroupUnits()) do
        if UnitExists(unit) then
            local name = view.UnitFullName(unit)
            local key = KeyOf(name)
            if key then
                local member = MemberOf(session, key)
                NoteName(member, name)
                local _, class = UnitClass(unit)
                member.class = Plain(class) or member.class
                member.slot = view.RosterSlot(unit, position)   -- 나간 사람은 마지막 자리가 남는다
            end
        end
    end
end

-- 득으로 세는 템(2026-12-06 부른 대로 셈, docs/LootCount/plans/2026-12-06-count-by-call-design.md):
-- "공장이 부른 대로 세고, 틀리면 누른다." 차례는 이렇다.
--   1. 공장 보관(held)이면 안 센다. 손으로 정한 값은 넘긴 뒤에 쓴다.
--   2. 손으로 정한 값(manual: true 1득, false 0득)이 있으면 그 값이다. 템 클릭과 사람 메뉴의 체크로 바꾼다.
--   3. 그 밖에는 자동이다(view.AutoCounts).
-- 설정은 셀 때마다 봐서, 레이드 중에 바꿔도 지난 템에 바로 맞는다.
-- 모의 시험: tests/LootCount/test_count_by_call.py (counts, counts_unheld, auto_counts)

-- 그 템을 마지막으로 부른 판: "main"(주특), "off"(부특), "all"(전원), nil(부르지 않음).
-- 예전 기록(2026-12-03 공격대 지원)의 부특 표시(offspec)는 부특 판으로 읽는다.
function view.CallOf(item)
    return item.call or (item.offspec and "off") or nil
end

-- 공격대 기록의 템이 설정 "득 등급"보다 낮은지. 등급을 모르면 고급으로 본다.
function view.BelowGrade(item)
    return item.raid == true and (item.quality or MIN_QUALITY) < (db and db.raidMinQuality or MIN_QUALITY)
end

-- 자동 셈: 예전 "득에서 빼기"(noCount), 선입, 도안은 안 센다(도안은 득 아님, 2026-11-17 파티 룰).
-- 내가 전리품 담당자로 나눈 템(dist)은 주특으로 부른 것만 센다. 부특 판은 설정 "부특도 1득"을 따르고, 전원 판과
-- 부르지 않은 템(인원수 주사위 등)은 안 센다. 그 밖의 템(5인, 공대원)은 전원 판이면 안 세고, 부특 판은 설정을
-- 따르고, 공격대 기록이면 등급이 설정 "득 등급"보다 낮을 때 안 센다.
function view.AutoCounts(item)
    if item.noCount or item.excluded or item.recipe or item.boe then   -- boe: 주사위로 이긴 착귀(표시만, 2026-12-08)
        return false
    end
    local call = view.CallOf(item)
    local offCounts = db ~= nil and db.offspecCounts == true
    if item.dist then
        if call == "main" then
            return true
        end
        return call == "off" and offCounts
    end
    if call == "all" or (call == "off" and not offCounts) then
        return false
    end
    return not view.BelowGrade(item)
end

-- 보관을 뺀 셈: 손으로 정한 값이 있으면 그 값. 보관 템이면 넘긴 뒤(거래, 이긴 판, 보관 풀기)의 값이다.
function view.CountsUnheld(item)
    if item.manual ~= nil then
        return item.manual
    end
    return view.AutoCounts(item)
end

local function Counts(item)
    return not item.held and view.CountsUnheld(item)
end

-- 득으로 안 세는 까닭(템 툴팁). Counts와 같은 차례이고, 세면 nil.
-- held(보관), manual(손으로 0득, 예전 득에서 빼기), reserved(선입), recipe(도안), offspec(부특 판), all(전원 판),
-- uncalled(내가 나눈 템인데 주특으로 부르지 않음), grade(공격대 득 등급 아래)
-- 모의 시험: tests/LootCount/test_count_by_call.py (no_count_reason)
function view.NoCountReason(item)
    if item.held then
        return "held"
    elseif item.manual ~= nil then
        return not item.manual and "manual" or nil
    elseif item.noCount then
        return "manual"
    elseif item.excluded then
        return "reserved"
    elseif item.recipe then
        return "recipe"
    elseif item.boe then
        return "boe"
    end
    local call = view.CallOf(item)
    local offCounts = db ~= nil and db.offspecCounts == true
    if item.dist then
        if call == "main" or (call == "off" and offCounts) then
            return nil
        end
        return call == "off" and "offspec" or call == "all" and "all" or "uncalled"
    end
    if call == "all" then
        return "all"
    elseif call == "off" and not offCounts then
        return "offspec"
    elseif view.BelowGrade(item) then
        return "grade"
    end
    return nil
end

-- 까닭마다 툴팁 줄: 글 이름과 색
view.REASON_TIPS = {
    held = { "tipHeld", 1, 0.62, 0.25 },
    manual = { "tipNoCount", 1, 0.38, 0.38 },
    reserved = { "tipReserved", 1, 0.82, 0 },
    recipe = { "tipRecipeNoCount", 0.4, 0.8, 1 },
    boe = { "tipBoe", 0.5, 0.83, 0.75 },
    offspec = { "tipOffspec", 0.75, 0.5, 1 },
    all = { "tipAll", 0.7, 0.7, 0.7 },
    uncalled = { "tipUncalled", 0.7, 0.7, 0.7 },
    grade = { "tipLowGrade", 0.7, 0.7, 0.7 },
}

-- 템 클릭(2026-12-06): 1득과 0득을 바꾼다. 보관 템은 공장 득은 그대로 두고 넘길 때 쓸 값을 바꾼다.
-- 바꾼 값이 자동과 같으면 손으로 정한 값을 지워 자동으로 돌아간다. 예전 "득에서 빼기"는 이때 정리한다.
-- 모의 시험: tests/LootCount/test_count_by_call.py (toggle_count)
function view.ToggleCount(item)
    local want = not view.CountsUnheld(item)
    item.noCount = nil
    if want == view.AutoCounts(item) then
        item.manual = nil
    else
        item.manual = want
    end
end

-- 부른 판을 붙인다([부르기], 시체 판, 채팅으로 부른 판, 판 종류 버튼). 마지막에 한 것이 이기므로 손으로 정한 값과
-- 예전 표시(득에서 빼기, 부특)를 지운다. 모의 시험: tests/LootCount/test_count_by_call.py (set_call)
function view.SetCall(item, kind)
    item.call = kind
    item.manual, item.noCount, item.offspec = nil, nil, nil
end

-- 부르기 전 값(view.SetCall이 바꾸는 값). 주사위 창에서 판의 템을 바꾸면 그 판이 부른 앞 템 기록을 이 값으로
-- 되살린다(2026-12-07 코드 검토 뒤, Rolls.lua ChangeItem). 모의 시험: tests/LootCount/test_raid_rolls.py (call_state)
function view.CallState(item)
    return { call = item.call, manual = item.manual, noCount = item.noCount, offspec = item.offspec }
end

-- 템 표시: 아이콘 배지(한 글자)와 사람 툴팁의 꼬리표(낱말)가 같은 차례와 색을 쓴다.
-- 선입 > 도안 > 보관 > 빼기 > 부특(부른 부특 판). 손으로 정한 템은 보관이면 "보", 0득이면 "빼", 1득이면 배지가
-- 없다(2026-12-06). 전원 판과 부르지 않은 템은 배지 없이 흐린 아이콘이다(까닭은 툴팁에).
-- 차비("차")는 격자에서 게임 주사위 기록이 있을 때만 맨 끝에 붙는다.
view.MARKS = {
    { flag = "excluded", badge = "badgeReserved", tag = "reservedTag", color = "ffd100" },
    { flag = "recipe", badge = "badgeRecipe", tag = "tagRecipe", color = "66ccff" },
    { flag = "boe", badge = "badgeBoe", tag = "tagBoe", color = "7fd4c0" },     -- 주사위로 이긴 착귀(표시만, 2026-12-08)
    { flag = "held", badge = "badgeHeld", tag = "tagHeld", color = "ff9f40" },
    { flag = "noCount", badge = "badgeNoCount", tag = "tagNoCount", color = "ff6060" },
    { flag = "offspec", badge = "badgeOffspec", tag = "tagOffspec", color = "c080ff" },
}

function view.Mark(item)
    local manual = item.manual
    for _, mark in ipairs(view.MARKS) do
        local flag, on = mark.flag, nil
        if manual ~= nil then
            on = (flag == "held" and item.held) or (flag == "noCount" and manual == false)
        elseif flag == "offspec" then
            on = view.CallOf(item) == "off"
        else
            on = item[flag]
        end
        if on then
            return mark
        end
    end
    return nil
end

-- 모의 시험: tests/LootCount/test_count_by_call.py (badge)
function view.Badge(item, greedLike)
    local mark = view.Mark(item)
    if mark then
        return "|cff" .. mark.color .. L[mark.badge] .. "|r"
    end
    return greedLike and ("|cffb0b0b0" .. L.badgeGreed .. "|r") or ""
end

function view.Tag(item)
    local mark = view.Mark(item)
    return mark and ("  |cff" .. mark.color .. L[mark.tag] .. "|r") or ""
end

-- 부른 판을 붙이거나 보관을 풀 기록: 내 몫이고 같은 템(아이디)이며 판 기록(sale)이 없는 것.
-- 보관인 템을 먼저, 오래된 것부터(거래로 옮길 때 Trades.lua MoveItems도 오래된 것부터 옮긴다). 보관 가운데
-- 아직 부른 판이 없는 템을 먼저(두 번째 코드 검토 뒤: 같은 템 둘을 차례로 부르면 두 번째 부름이 앞 판 승자의
-- 템을 고쳐 쓰지 않게). 보관이 없으면 아직 부른 판이 없는 템 가운데 새것(코드 검토 뒤 2026-12-06: 시체에 있는
-- 같은 템을 채팅으로 불렀을 때, 부른 대로 센 지난 템의 득을 고쳐 쓰지 않게). heldOnly면 보관인 템만 본다.
-- 모의 시험: tests/LootCount/test_count_by_call.py (mark_target)
function view.MarkTarget(session, id, heldOnly)
    local me, held, last = view.Me(), nil, nil
    for _, item in ipairs(session.items) do
        if item.id == id and item.owner == me and not item.sale then
            local uncalled = view.CallOf(item) == nil
            if item.held then
                if uncalled then
                    return item
                end
                held = held or item
            elseif uncalled then
                last = item
            end
        end
    end
    if held or heldOnly then
        return held
    end
    return last
end

local function CountOf(session, key)
    local count = 0
    for _, item in ipairs(session.items) do
        if item.owner == key and Counts(item) then
            count = count + 1
        end
    end
    return count
end

local function CountAll(session)
    local count = 0
    for _, item in ipairs(session.items) do
        if Counts(item) then
            count = count + 1
        end
    end
    return count
end

local function ReleaseOrder()
    heldOrder = nil
    if frame then
        frame:SetScript("OnUpdate", nil)
    end
end

-------------------------------------------------------------------------------
-- 선입. claim = { owner(이름 열쇠), name, class, link, id, note, at, done(그 사람이 얻음) }
-- 기록마다 session.claims에 둔다. 본 창 "다음 판" 쪽에서 적은 것은 db.nextClaims에 두었다가 새 판이 시작되거나
-- (던전 전 판 포함) 던전에 들어갈 때 그 기록에 붙인다.
-------------------------------------------------------------------------------
local NOTE_ICON = "Interface\\Icons\\INV_Misc_Note_01"

local function ClaimsOf(session)
    session.claims = session.claims or {}
    return session.claims
end

local function ClaimIcon(claim)
    if claim.id and GetItemInfoInstant then
        local _, _, _, _, icon = GetItemInfoInstant(claim.id)
        return icon or 134400
    end
    return NOTE_ICON
end

-- "다음 판" 쪽에 적어 둔 선입을 이 기록으로 옮긴다(새 판이 시작되거나 던전에 들어갈 때).
local function AttachNextClaims(session)
    local count = #db.nextClaims
    if count == 0 or not session then
        return
    end
    local claims = ClaimsOf(session)
    for _, claim in ipairs(db.nextClaims) do
        table.insert(claims, claim)
    end
    wipe(db.nextClaims)
    if viewIndex == -1 then
        viewIndex, scrollOffset = 0, 0    -- 다음 판 쪽을 보던 중이면 선입이 붙은 새 기록을 보여 준다
    end
    Say(string.format(L.claimsAttached, count))
end

-- 기록에 들어온 템이 선입 템인지 본다. 그 사람의 선입이면 득에서 빼고 true를,
-- 다른 사람이 선입한 템이면 그 선입을 두 번째 값으로 돌려준다.
local function MatchClaim(session, item)
    local other
    for _, claim in ipairs(session.claims or {}) do
        if claim.id == item.id and not claim.done then
            if claim.owner == item.owner then
                claim.done = true
                item.excluded, item.claimed = true, true
                return true, nil
            end
            other = other or claim
        end
    end
    return false, other
end

-- 선입을 지운다. 그 선입으로 득에서 뺀 템이 있으면 다시 득으로 센다.
local function RemoveClaim(session, claims, claim)
    for index, value in ipairs(claims) do
        if value == claim then
            table.remove(claims, index)
            break
        end
    end
    if session and claim.done then
        for _, item in ipairs(session.items) do
            if item.claimed and item.id == claim.id and item.owner == claim.owner then
                item.claimed, item.excluded = nil, nil
                break
            end
        end
    end
end

-------------------------------------------------------------------------------
-- 모집 중에 쓰는 판(2026-12-07 사용자 요청 "흐름상 이미 파티 하고 모집할 때 작성해야 하거든?"): 던전 밖에서
-- 그룹이 모이면(또는 … 메뉴 "새 판 시작") "던전 전" 판(map 없음)을 시작한다. 모집 중의 선입·골팟·거래·명단은
-- 그 판에 적히고, 던전에 들어가면 CheckInstance가 그 판에 던전을 붙인다.
-- 설계: docs/LootCount/plans/2026-12-07-recruit-record-design.md, 모의 시험: tests/LootCount/test_recruit_record.py
-------------------------------------------------------------------------------
view.SETTLE_SECONDS = 10          -- 로딩 화면 뒤 이만큼은 그룹이 모인 것으로 보지 않는다(그룹 정보가 늦게 올 수 있다)

-- 혼자였다가 그룹이 됐을 때 새 판을 시작할지. same은 붙일 수 있는 던전 전 판이 지금 그룹의 판인지(view.SameGroup),
-- complete는 그룹 이름을 다 읽었는지. 로딩 화면 뒤 10초 안(settled가 아님)에는 그룹 정보가 늦게 와서 모인 것처럼 보일
-- 수 있으므로, 이름을 다 읽었고 던전 전 판이 다른 그룹의 것일 때만 시작한다(그 판을 다른 그룹이 가져가지 않게).
function view.StartOnForm(settled, attachable, same, complete)
    if settled then
        return not (attachable and same)
    end
    return attachable and complete and not same
end

-- 쉰 지 4시간 안의 "던전 전" 판인지. 던전에 들어가면 이 판에 던전을 붙이고, 그룹이 다시 모여도 새 판 대신 이 판을 쓴다.
function view.Attachable(session, now)
    return session ~= nil and session.map == nil and now - (session.lastActive or 0) <= STALE_SECONDS
end

-- 득, 선입, 거래, 주사위, 골팟 표시, 정산 입력이 하나도 없는 판(명단은 보지 않는다).
function view.IsEmptyRecord(session)
    return #(session.items or {}) == 0 and #(session.claims or {}) == 0 and #(session.trades or {}) == 0
        and #(session.rolls or {}) == 0 and session.mode == nil and session.payout == nil
end

-- 새 판이 생길 때 지금 판을 이전 기록에 남길지. "던전 전" 판은 비어 있지 않을 때만(명단만 있으면 버린다),
-- 던전 기록은 예전처럼 득이나 사람이 있을 때.
function view.KeepRecord(old)
    if not old then
        return false
    end
    if old.map == nil then
        return not view.IsEmptyRecord(old)
    end
    return #old.items > 0 or next(old.members) ~= nil
end

-- 지금 그룹에 있는 사람 키(키 -> true, 혼자면 나만)와, 모두의 이름을 읽었는지. 공격대로 바꾸는 중이거나
-- 이름이 아직 "알 수 없음"이면 빠진 사람이 있다(그때는 나간 사람을 빼거나 다른 그룹으로 보지 않는다).
function view.GroupKeys()
    local keys, complete = {}, true
    for _, unit in ipairs(GroupUnits()) do
        local key = UnitExists(unit) and KeyOf(UnitName(unit)) or nil
        if key then
            keys[key] = true
        else
            complete = false
        end
    end
    return keys, complete
end

-- 다시 모인 그룹이 이 던전 전 판의 그룹인지(코드 검토 뒤 2026-12-07). 판에 나 말고 아무도 없으면(혼자 "새 판 시작"으로
-- 미리 만든 판) 같은 그룹으로 보고, 있으면 그중 한 사람이라도 지금 그룹에 있어야 한다. 다른 그룹이면 새 판을 시작한다.
function view.SameGroup(session, present, me)
    local others = false
    for key in pairs(session.members or {}) do
        if key ~= me then
            if present[key] then
                return true
            end
            others = true
        end
    end
    return not others
end

-- 던전 전 판에서 그룹을 떠났고 득·선입·거래가 없는 사람을 뺀다(모집 중에 들렀다 나간 사람이 명단에 남지 않게).
-- 본 창 사람 메뉴 "명단에서 빼기"의 조건(득·선입 없음)에 거래를 더했다(거래는 그 판 사람이어야 붙는다).
function view.PruneDeparted(session, present)
    local keep = {}
    for _, item in ipairs(session.items or {}) do
        keep[item.owner or ""] = true
    end
    for _, claim in ipairs(session.claims or {}) do
        keep[claim.owner or ""] = true
    end
    for _, trade in ipairs(session.trades or {}) do
        keep[trade.who or ""] = true
    end
    for key in pairs(session.members) do
        if not present[key] and not keep[key] then
            session.members[key] = nil
        end
    end
end

local function StartSession(mapID, name, kind, reason, trigger)
    local old = db.session
    if view.KeepRecord(old) then
        table.insert(db.history, 1, old)
        while #db.history > HISTORY_SIZE do
            table.remove(db.history)
        end
    end
    db.session = {
        started = time(), lastActive = time(),
        map = mapID, mapName = name, kind = kind,
        members = {}, items = {}, claims = {},
    }
    viewIndex, scrollOffset = 0, 0
    ReleaseOrder()
    -- 던전 전 판(mapID 없음)도 지금 그룹으로 명단을 채우고 다음 판 선입을 옮긴다(2026-12-07, 전에는 알리기만 했다).
    UpdateRoster(db.session)
    Say((mapID and (name or "?") or L.beforeDungeon) .. ": " .. (reason or L.recordNew)
        .. " |cff8f8f8f(" .. L.slash .. ")|r")
    AttachNextClaims(db.session)
    Refresh()
    -- 던전 입장(enter)·초기화 판(reset)으로 시작했으면 Entry.lua가 창을 열고 입장 안내를 띄운다.
    if trigger and ns.OnSessionStart then
        ns.OnSessionStart(old, trigger)
    end
end

-- 파티·공격대로 던전에 있을 때: 다른 곳이거나 오래된 기록이면 새로 시작하고, 아니면 이어 간다.
local function CheckInstance()
    local mapID, name, kind = InstanceInfo()
    if not mapID or not IsInGroup() then
        return
    end
    local session = db.session
    -- 던전 전 판(모집 중에 쓴 판)은 4시간 안이면 이 던전에 붙인다. 오래된 판이면 아래에서 새로 시작한다.
    if session and session.map == nil and view.Attachable(session, time()) then
        session.map, session.mapName, session.kind = mapID, name, kind
        session.lastActive = time()
        UpdateRoster(session)
        Say((name or "?") .. ": " .. L.recordStart .. " |cff8f8f8f(" .. L.slash .. ")|r")
        AttachNextClaims(session)
        view.CountEvent("recruit.attached")
        if ns.OnSessionStart then
            ns.OnSessionStart(nil, "attach")
        end
    elseif not session or session.map ~= mapID or time() - (session.lastActive or 0) > STALE_SECONDS then
        StartSession(mapID, name, kind, nil, "enter")
    else
        session.lastActive = time()
        UpdateRoster(session)
        -- 5인 던전은 초기화된 판인지 확인한 뒤(CheckCopy) 붙인다.
        if kind == "raid" then
            AttachNextClaims(session)
        end
    end
end

-- 모집하는 그룹(home)에 있는지. 전장처럼 자동으로 묶이는 인스턴스 그룹은 모집이 아니라서 뺀다.
function view.InHomeGroup()
    return IsInGroup(LE_PARTY_CATEGORY_HOME) == true
end

-- 로딩 화면(PLAYER_ENTERING_WORLD)마다 지금 그룹 상태를 적고, 10초 동안은 그룹이 모인 것으로 보지 않는다.
-- 접속과 /reload 직후에는 그룹 정보가 늦게 와서 "혼자 → 그룹"처럼 보일 수 있다.
function view.SettleGroup()
    view.wasInGroup = view.InHomeGroup()
    view.settleAt = GetTime() + view.SETTLE_SECONDS
end

-- GROUP_ROSTER_UPDATE(CheckInstance 다음). 인스턴스(던전, 전장) 안이면 하지 않는다.
-- 던전 밖에서 그룹이 모이면 새 "던전 전" 판을 시작한다(view.StartOnForm). 쉰 지 4시간 안의 던전 전 판이 있고 모인
-- 그룹이 그 판의 그룹이면(view.SameGroup) 그 판을 쓴다. 그 밖에는 붙일 수 있는 던전 전 판(view.Attachable)의 명단을
-- 지금 그룹에 맞추고(이름을 다 읽었으면 나간 사람 빼기) 마지막 활동 시각을 갱신한다(Trades.lua가 거래를 붙이는 기준).
-- 오래된 판은 건드리지 않는다.
function view.OnGroupChanged()
    local inGroup = view.InHomeGroup()
    local was = view.wasInGroup
    view.wasInGroup = inGroup
    if IsInInstance() then
        return
    end
    local now = time()
    local session = db.session
    local attachable = view.Attachable(session, now)
    local settled = GetTime() >= (view.settleAt or 0)
    local present, complete = view.GroupKeys()
    if was == false and inGroup then
        local same = attachable and view.SameGroup(session, present, KeyOf(UnitName("player")))
        if view.StartOnForm(settled, attachable, same, complete) then
            view.CountEvent(settled and "recruit.started" or "recruit.otherGroup")
            StartSession(nil, nil, nil, L.recordGroupFormed)
            return
        end
        -- 같은 그룹이라 그 판을 씀, 또는 로딩 직후라 시작하지 않음(게임에서 얼마나 생기는지 본다)
        view.CountEvent(settled and "recruit.reused" or "recruit.settling")
    end
    if inGroup and attachable then
        UpdateRoster(session)
        if complete then
            view.PruneDeparted(session, present)
        end
        session.lastActive = now
    end
end

-- … 메뉴 "새 판 시작"(던전 밖에서만 보인다): 그룹이 이어진 채로 다음 판을 모집할 때. 지난 판은 이전 기록으로 간다.
function view.NewRecord()
    if testSession then
        Say(L.testNoNewRecord)
        return
    end
    view.CountEvent("recruit.manual")
    StartSession(nil, nil, nil, L.recordNew)
end

-- 5인 던전은 들어온 뒤 처음 보는 몹 GUID의 서버·구역 번호로 인스턴스를 확인해, 초기화 뒤 다시 도는
-- 판을 새 기록으로 나눈다(ForeverDungeonJournal과 같은 방식). 들어올 때 한 마리만 보므로 도는
-- 중에는 나뉘지 않는다. 공격대는 여러 날에 걸쳐 돌 수 있어서 나누지 않는다.
local function CheckCopy(unit)
    if not copyCheckPending or not IsInGroup() then
        return
    end
    local session = db.session
    local mapID = InstanceInfo()
    if not session or not mapID or mapID ~= session.map then
        return
    end
    local guid = Plain(UnitGUID(unit))
    if type(guid) ~= "string" then
        return
    end
    local unitType, _, server, _, zone = strsplit("-", guid)
    if (unitType ~= "Creature" and unitType ~= "Vehicle") or not zone then
        return
    end
    copyCheckPending = false
    local copy = tostring(server) .. ":" .. tostring(zone)
    if session.kind == "party" and session.copy and session.copy ~= copy then
        StartSession(mapID, session.mapName, session.kind, L.recordReset, "reset")
    end
    db.session.copy = copy
    AttachNextClaims(db.session)
    Refresh()
end

-- 주사위에서 이긴 줄(won)과 가방에 들어온 줄(loot)이 한 템을 두 번 세지 않게 짝을 찾는다.
-- 이긴 줄 뒤의 획득 줄은 시간 제한 없이 찾는다(가방이 차서 늦게 주운 경우).
local function FindPair(session, id, key, via)
    local now = time()
    for index = #session.items, 1, -1 do
        local item = session.items[index]
        if item.id == id and item.owner == key and item.via ~= via and not item.paired
            and (item.via == "won" or now - item.at <= PAIR_SECONDS) then
            return item
        end
    end
    return nil
end

-- 득 장부에 넣을 템: 고급 이상이고 퀘스트 템이 아닌 획귀. 2026-12-06부터 공격대 기록에서 내가 전리품 담당자로
-- 나눈 착귀도 넣는다(공격대는 착귀도 부른 대로 나눈다. 5인·공대원 기록의 착귀는 예전처럼 넣지 않는다).
-- 모의 시험: tests/LootCount/test_count_by_call.py (recordable)
function view.Recordable(bindType, quality, classID, raidLooting)
    if not quality or quality < MIN_QUALITY or classID == CLASS_QUEST then
        return false
    end
    return bindType == BIND_ON_PICKUP or (bindType == BIND_ON_EQUIP and raidLooting == true)
end

-- 득 장부에 표시만 하는 착귀(2026-12-08, 10인 공격대에서 차비로 나간 착귀 "정령의 건틀릿"이 안 보였다. 사용자:
-- "득 포함은 안시키지만 표기는 해야 할 것 같아"): 주사위로 이긴(won) 희귀 이상 착귀이고 퀘스트 템이 아니다.
-- view.Recordable이 아닐 때만 쓴다(공장이 나눈 착귀는 예전처럼 부른 대로 센다). 고급(초록)은 쓰레기 줄이 넘치지
-- 않게 뺀다. 모의 시험: tests/LootCount/test_count_by_call.py (rolled_boe)
view.BOE_MIN_QUALITY = 3          -- 희귀(파랑)

function view.RolledBoe(bindType, quality, classID, via)
    return bindType == BIND_ON_EQUIP and via == "won" and quality ~= nil and quality >= view.BOE_MIN_QUALITY
        and classID ~= CLASS_QUEST
end

-- 템 정보를 불러와 득으로 셀 템이면 session에 넣는다. 실제 기록과 테스트가 같은 길을 쓴다.
-- done(결과, 알림 글, 선입): 결과는 "added"(넣음), "paired"(주사위 줄과 짝 맞춤), "skipped"(득 대상 아님).
-- 선입은 그 사람이 적어 둔 선입 템이라 자동으로 득에서 뺐는지다.
-- 템을 불러오는 사이 기록이 바뀌어도(던전 초기화) 줄이 나온 판의 기록에 넣는다.
local function AddLoot(session, name, link, via, done)
    local key = KeyOf(name)
    local id = tonumber(link:match("item:(%d+)"))
    local item = key and id and Item:CreateFromItemLink(link)
    if not item or item:IsItemEmpty() then
        done("skipped")
        return
    end
    -- 내가 나눈 템(dist, 2026-12-06)과 공장 보관(2026-12-03): 공격대 기록에서 내가 전리품 담당자로 나눌 칸이던 템
    -- (받을 사람이 있는 칸)이면 받은 사람이 누구든 내가 나눈 템이다. 내가 얻었으면 나눌 때까지 득에서 뺀다.
    -- 전리품 창은 곧 닫히니 줄이 온 지금 본다(템 정보는 늦게 올 수 있다).
    -- MasterLoot.lua가 판단한다(코드 검토 뒤: 등급 아래로 자동 획득한 템은 빼려고 그 창의 템만 본다).
    local mine = key == view.Me()
    local looting = ns.MasterLooting ~= nil and ns.MasterLooting(id) or false
    item:ContinueOnItemLoad(function()
        local _, _, quality, _, _, _, _, _, _, icon, _, classID, _, bindType = GetItemInfo(link)
        -- 짝은 먼저 맞춘다: 같은 템·같은 사람의 기록이 있어야 맞으므로 기록하지 않는 템에는 상관없고, 주사위로 이겨
        -- 표시만 하는 착귀(boe)의 획득 줄도 이긴 줄과 짝이 된다(2026-12-08).
        local pair = FindPair(session, id, key, via)
        if pair then
            pair.paired = true
            done("paired")
            return
        end
        -- 주사위로 이긴 희귀 이상 착귀는 표시만 한다(boe, 득 아님, 2026-12-08 "득 포함은 안시키지만 표기는").
        local recordable = view.Recordable(bindType, quality, classID, session.kind == "raid" and looting)
        local boe = not recordable and view.RolledBoe(bindType, quality, classID, via)
        if not (recordable or boe) then
            done("skipped")
            return
        end
        local member = MemberOf(session, key)
        NoteName(member, name)
        local record = {
            id = id, link = link, owner = key, at = time(), icon = icon, quality = quality, via = via,
            recipe = classID == CLASS_RECIPE or nil, boe = boe or nil,
        }
        -- 지금 주사위 판이 이 템의 판이면(Rolls.lua ns.RoundFor): 그 판에서 내가 이겨 받은 템은 보관하지 않는다.
        -- 종류를 정해 부른 판(explicit)이면 받은 사람이 누구든(내가 먹어 보관하는 템도) 그 판 종류를 붙인다. 기록은
        -- 판에도 남겨(records), 넘긴 뒤 판 종류를 바꿔도 따라가게 한다.
        -- 모의 시험: tests/LootCount/test_count_by_call.py (loot_flags)
        local round = ns.RoundFor and ns.RoundFor(id, session.test == true) or nil
        local won = round ~= nil and round.winner == key
        if session.kind == "raid" then
            record.raid = true
            record.dist = looting or nil
            record.held = (mine and db.holdAsLooter ~= false and looting and not won) or nil
            record.wasHeld = record.held     -- 나눌 템: 잘못 넘겨 돌려받으면 다시 보관한다(Trades.lua)
        end
        if round then
            if round.explicit then
                record.call = round.kind
            end
            if round.records then
                table.insert(round.records, record)
            end
        end
        table.insert(session.items, record)
        local claimed, other = MatchClaim(session, record)
        session.lastActive = time()
        Refresh()
        local note
        local reason = view.NoCountReason(record)
        if claimed then
            note = string.format(L.noticeReserved, ColoredName(member, key), link)
        else
            if record.recipe then
                note = string.format(L.noticeRecipe, ColoredName(member, key), link)
            elseif reason then
                -- 보관, 부특, 등급 아래: "레야 보관: [템] (득 아님)"(코드 검토 뒤, "N득"으로 헷갈리지 않게)
                note = string.format(L.noticeNoCount, ColoredName(member, key), L["reasonWord_" .. reason] or "", link)
            else
                note = string.format(L.noticeWon, ColoredName(member, key), CountOf(session, key), link)
            end
            if other then
                note = note .. " " .. string.format(L.noticeOtherReserve, other.name or "?")
            end
        end
        done("added", note, claimed)
    end)
end

-- 실제 전리품 줄: 지금 기록이 이 던전의 것이고 그룹일 때만 센다.
local function Record(name, link, via)
    local session = db.session
    local mapID = InstanceInfo()
    if not session or not mapID or mapID ~= session.map or not IsInGroup() then
        return
    end
    AddLoot(session, name, link, via, function(outcome, note)
        if outcome == "added" and db.notify then
            Say(note)
        end
    end)
end

-- 시간 순서 자리에 넣는다(채운 템이 그 판 때의 자리에 보이게). 모의 시험: tests/LootCount/test_rolled_boe.py
function view.InsertByTime(items, record)
    for index, item in ipairs(items) do
        if (item.at or 0) > record.at then
            table.insert(items, index, record)
            return
        end
    end
    table.insert(items, record)
end

-- 이미 빠진 착귀 채우기(2026-12-08, 사용자가 "채워 넣기"를 골랐다): 이 기록의 전리품 주사위 판(session.rolls,
-- GameRolls.lua) 가운데 승자가 있고 표시할 착귀(view.RolledBoe)인데, 같은 템·같은 사람의 기록이 그 판 시간 근처
-- (5분)에 없으면 표시만 하는 착귀(boe)로 넣는다. 기록마다 한 번(boeFilled)이고 접속·/reload 뒤에 부른다.
-- 이 뒤로는 AddLoot가 이긴 줄에서 바로 넣는다. 모의 시험: tests/LootCount/test_rolled_boe.py (fill_rolled_boe)
function view.FillRolledBoe(session)
    if not session or session.boeFilled then
        return
    end
    session.boeFilled = true
    local FILL_MATCH_SECONDS = 300
    for _, drop in ipairs(type(session.rolls) == "table" and session.rolls or {}) do
        local winner, link, id = drop.winner, drop.link, drop.id
        local item = winner and id and type(link) == "string" and Item:CreateFromItemLink(link)
        if item and not item:IsItemEmpty() then
            item:ContinueOnItemLoad(function()
                local _, _, quality, _, _, _, _, _, _, icon, _, classID, _, bindType = GetItemInfo(link)
                if not view.RolledBoe(bindType, quality, classID, "won") then
                    return
                end
                local at = drop.doneAt or drop.at or time()
                for _, record in ipairs(session.items) do
                    if record.id == id and record.owner == winner and math.abs((record.at or 0) - at) <= FILL_MATCH_SECONDS then
                        return
                    end
                end
                local member = MemberOf(session, winner)
                for _, player in ipairs(drop.players or {}) do
                    if player.key == winner then
                        NoteName(member, player.name)
                        member.class = member.class or player.class
                    end
                end
                view.InsertByTime(session.items, {
                    id = id, link = link, owner = winner, at = at, icon = icon, quality = quality, via = "won",
                    boe = true, filled = true, raid = session.kind == "raid" or nil,
                })
                if db.notify then
                    Say(string.format(L.noticeBoeFilled, ColoredName(member, winner), link))
                end
                Refresh()
            end)
        end
    end
end

-- 템 링크만 뽑는다. 주사위 숫자 같은 다른 색 글자가 붙어 와도 템 링크를 고른다.
local function ItemLink(text)
    if type(text) ~= "string" then
        return nil
    end
    return text:match("(|c[^|]*|Hitem:.-|r)") or text:match("(|Hitem:.-|h.-|h)")
end

-- 전리품 줄 하나를 읽어 이름, 템 링크, via를 돌려준다. 전리품 줄이 아니면 nil.
-- 남의 줄 꼴로 나를 "당신"이라고 부르는 경우도 나로 본다(ForeverDungeonJournal의 IsMe와 같은 처리).
local function ParseLoot(text)
    BuildPatterns()
    for _, pattern in ipairs(patterns) do
        local args = Match(pattern, text)
        if args then
            if pattern.self then
                return UnitName("player"), ItemLink(args[1]), pattern.via
            end
            local name = args[1]
            if type(name) == "string" and YOU and name:lower() == YOU:lower() then
                name = UnitName("player")
            end
            return name, ItemLink(args[2]), pattern.via
        end
    end
    return nil
end

local function OnLootChat(text)
    text = Plain(text)
    if type(text) ~= "string" then
        return
    end
    local name, link, via = ParseLoot(text)
    if not link then
        return
    end
    Record(name, link, via)
    if testSession then
        Say(string.format(L.realLootRead, Short(name) or "?", link))
    end
end

-------------------------------------------------------------------------------
-- 보기용 목록: 사람마다 득 수와 템. 기본은 파티 순서, … 메뉴에서 득이 적은 순(저득주 판단용)을 고른다(2026-12-06).
-------------------------------------------------------------------------------
-- 지금 기록의 던전 안에서 그룹으로 도는 중인지(5인 던전은 판 확인이 끝난 뒤). 아니면 다음 판 선입이 있을 때
-- 본 창이 "다음 판" 쪽을 먼저 보여 준다(HasNextRun).
local function InRecordedRun()
    local session = db.session
    local mapID = InstanceInfo()
    return session ~= nil and mapID ~= nil and mapID == session.map and IsInGroup()
        and not (copyCheckPending and session.kind == "party")
end

-- 본 창의 "다음 판" 쪽: 다음 판 선입이 있고, 지금 기록의 던전을 도는 중이 아닐 때 보인다.
local function HasNextRun()
    return #db.nextClaims > 0 and not InRecordedRun()
end

-- "다음 판" 쪽에 보일 임시 기록: 지금 그룹과 다음 판 선입. 저장하지 않는다. claims는 db.nextClaims
-- 그 자체라 이 쪽에서 선입을 지우면 실제로 지워진다.
local function NextRunSession()
    local session = { upcoming = true, members = {}, items = {}, claims = db.nextClaims, started = time() }
    UpdateRoster(session)
    return session
end

local function ViewedSession()
    if testSession then
        return testSession
    end
    if viewIndex == -1 then
        return NextRunSession()
    end
    if viewIndex == 0 then
        return db.session
    end
    return db.history[viewIndex]
end

-- 지금 그룹에 있는 사람: 키 -> 지금 자리(view.RosterSlot). 둘째 값은 키 -> 번호(view.SeatNumbers).
-- 그룹이 아니면 nil(아무도 흐리게 하지 않고 번호도 없다). 공격대에서 파티 번호를 하나라도 못 읽으면(자리가 100 아래)
-- 번호는 nil이다. 공장이 번호를 보고 템을 넘기므로 그럴듯한 틀린 번호보다 빈칸이 낫다.
-- 모의 시험: test_member_numbers.py (present_keys)
local function PresentKeys()
    if not IsInGroup() then
        return nil
    end
    local present, seats, unread = {}, {}, false
    local raid = IsInRaid()
    for position, unit in ipairs(GroupUnits()) do
        local key = UnitExists(unit) and KeyOf(UnitName(unit)) or nil
        local slot = view.RosterSlot(unit, position)
        unread = unread or (raid and slot < 100)
        table.insert(seats, { key = key, slot = slot })
        if key then
            present[key] = slot
        end
    end
    return present, not unread and view.SeatNumbers(seats) or nil
end

-- 본 창 사람 목록의 정렬 비교(2026-12-06 파티 순서·득 적은 순, 2026-12-07 머리글 정렬 "번호 이름 획득 컬럼 누르면
-- 각 컬럼으로 정렬"). mode는 db.memberSort, desc는 머리글을 다시 눌러 거꾸로인지.
--   "party"(번호, 기본): 지금 그룹에 있는 사람이 먼저이고, 그 안은 파티 순서 자리다. 자리는 지금 그룹에 있으면 지금
--     자리(entry.slot, 던전 밖에서 파티를 옮겨도 번호 차례와 맞게), 아니면 적어 둔 자리(member.slot, UpdateRoster)다.
--     거꾸로면 자리만 거꾸로이고, 있는 사람 먼저와 자리를 모르는 사람(예전 기록) 뒤는 그대로다.
--   "name"(이름): 가나다 순(UTF-8 바이트 순이 한글 가나다 순과 같다).
--   "count"(획득): 득 적은 순(저득주 판단용), 거꾸로면 많은 순.
-- 같으면 이름 순(늘 바른 방향), 그다음 키 순. 설계: docs/LootCount/plans/2026-12-07-header-sort-design.md
-- 모의 시험: tests/LootCount/test_member_sort.py (row_before)
function view.RowBefore(a, b, mode, desc)
    if mode == "count" then
        if a.count ~= b.count then
            if desc then
                return a.count > b.count
            end
            return a.count < b.count
        end
    elseif mode == "name" then
        local nameA, nameB = a.member.name or a.key, b.member.name or b.key
        if nameA ~= nameB then
            if desc then
                return nameA > nameB
            end
            return nameA < nameB
        end
        return a.key < b.key
    else
        local presentA, presentB = a.present == true, b.present == true
        if presentA ~= presentB then
            return presentA
        end
        local slotA, slotB = a.slot or a.member.slot, b.slot or b.member.slot
        if slotA ~= slotB then
            if not (slotA and slotB) then
                return slotA ~= nil
            end
            if desc then
                return slotA > slotB
            end
            return slotA < slotB
        end
    end
    local nameA, nameB = a.member.name or a.key, b.member.name or b.key
    if nameA ~= nameB then
        return nameA < nameB
    end
    return a.key < b.key
end

local function BuildRows(session)
    local list, byKey = {}, {}
    -- 번호(entry.number)와 지금 자리(entry.slot)는 지금 기록 화면에서 지금 그룹과 맞춘다(나간 사람, 지난 기록, 그룹이
    -- 아닐 때는 번호 없음). 다음 판 화면(지금 그룹 + 선입한 사람)은 번호만 맞추고 예전처럼 아무도 흐리게 하지 않는다.
    -- 테스트는 나가지 않은 가짜 파티원을 들어온 자리 차례로 센다. 모의 시험: test_member_numbers.py (build_rows)
    local present, numbers
    if session.test then
        local seats = {}
        for key, member in pairs(session.members) do
            if not member.absent and member.slot then
                table.insert(seats, { key = key, slot = member.slot })
            end
        end
        table.sort(seats, function(a, b)
            return a.slot < b.slot
        end)
        numbers = view.SeatNumbers(seats)
    elseif viewIndex == 0 then
        present, numbers = PresentKeys()
    elseif viewIndex == -1 then
        numbers = select(2, PresentKeys())
    end
    local function Add(key, member)
        local here, slot
        if session.test then
            here = not member.absent       -- 테스트의 가짜 파티원은 그룹 대신 이 표시로 나간 사람을 흉내 낸다
        else
            slot = present and present[key]
            here = not present or slot ~= nil
        end
        local entry = { key = key, member = member, items = {}, count = 0, present = here, slot = slot,
            number = numbers and numbers[key], claims = {}, claimList = {} }
        byKey[key] = entry
        table.insert(list, entry)
        return entry
    end
    for key, member in pairs(session.members) do
        Add(key, member)
    end
    for _, item in ipairs(session.items) do
        local entry = byKey[item.owner] or Add(item.owner, { name = item.owner })
        table.insert(entry.items, item)
        if Counts(item) then
            entry.count = entry.count + 1
        end
    end
    -- claimList: 그 사람의 선입 전부(툴팁에), claims: 아직 안 나온 선입(흐린 아이콘으로).
    for _, claim in ipairs(session.claims or {}) do
        local entry = byKey[claim.owner] or Add(claim.owner, { name = claim.name, class = claim.class })
        table.insert(entry.claimList, claim)
        if not claim.done then
            table.insert(entry.claims, claim)
        end
    end
    -- 정렬: 고치는 중에 붙잡은 차례(heldOrder)가 먼저, 그다음 머리글로 고른 순서(view.RowBefore).
    local mode, desc = db.memberSort or "party", db.memberSortDesc == true
    table.sort(list, function(a, b)
        if heldOrder then
            local first, second = heldOrder[a.key] or math.huge, heldOrder[b.key] or math.huge
            if first ~= second then
                return first < second
            end
        end
        return view.RowBefore(a, b, mode, desc)
    end)
    return list
end

-- 255바이트 한도에 맞춰 여러 줄로 나눈다.
local function PackLines(head, parts, separator, lines)
    local line = head
    for index, part in ipairs(parts) do
        local piece = (line == head and "" or separator) .. part
        if #line + #piece > MESSAGE_BYTES and line ~= head then
            table.insert(lines, line)
            line = head .. part
        else
            line = line .. piece
        end
        if index == #parts then
            table.insert(lines, line)
        end
    end
end

-- 같은 이름표의 무리를 토막으로 만든다: "차비: " + "Arden 83 > 별 26". 한 토막이 한 줄 한도를 넘으면
-- 이름표를 다시 붙여 나눈다. 공지 둘째 줄(GameRolls.lua, Rolls.lua)에 쓴다.
local function PackGroup(label, pieces, joiner, parts)
    local part
    for _, piece in ipairs(pieces) do
        local longer = part and (part .. joiner .. piece) or (label .. piece)
        if part and #longer > MESSAGE_BYTES then
            table.insert(parts, part)
            part = label .. piece
        else
            part = longer
        end
    end
    if part then
        table.insert(parts, part)
    end
end

-- 애드온이 채팅에 올린 줄(2026-12-06): 그 줄이 내 채팅으로 돌아오면 Rolls.lua가 판 종류 말을 읽지 않는다
-- (결과 공지 첫 줄 "[템] · 주특 · 저득 우선"으로 새 판이 열리지 않게). 링크는 보이는 이름만 남겨 맞춘다
-- (서버가 링크 칸을 바꿔 돌려줄 수 있다). 모의 시험: tests/LootCount/test_raid_rolls.py (plain_line, was_sent)
view.sent = {}
view.SENT_SECONDS, view.SENT_KEEP = 10, 20

-- 색은 |cffxxxxxx와 포에버 링크의 |cnIQ4: 둘 다 걷는다(코드 검토 뒤).
function view.PlainLine(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1"))
end

-- 줄들을 파티·공격대 채팅에 올린다. 테스트이거나 그룹이 아니면 내 채팅창에만 보인다.
local function SendLines(lines, test)
    local channel
    if test then
        Say(L.shareTestOnly)
    elseif IsInRaid() then
        channel = "RAID"
    elseif LE_PARTY_CATEGORY_INSTANCE and IsInGroup(LE_PARTY_CATEGORY_INSTANCE) then
        channel = "INSTANCE_CHAT"
    elseif IsInGroup() then
        channel = "PARTY"
    else
        Say(L.shareNoGroup)
    end
    for _, line in ipairs(lines) do
        if channel and pcall(SendChat, line, channel) then
            table.insert(view.sent, 1, { plain = view.PlainLine(line), at = GetTime() })
            view.sent[view.SENT_KEEP + 1] = nil
        else
            Say(line)
        end
    end
end

local function ShareSummary()
    if InCombatLockdown() then
        Say(L.shareInCombat)
        return
    end
    local session = ViewedSession()
    if session and session.upcoming then
        session = db.session              -- "다음 판" 쪽에서는 지금 기록의 득을 공유한다
    end
    -- 득 수마다 한 줄씩 많은 쪽부터: "2득: 만두" / "1득: Jiho" / "무득: 구름, 바람". 머리말 줄("[득 현황]")은
    -- 2026-11-23 사용자 요청으로 뺐다(주사위 공지와 같게). 선입은 올리지 않는다(선입 템은 득에서도 빠져 있다).
    -- 무득은 지금 그룹에 있는 사람만, 이름은 짧은 이름(첫 낱말). 한 줄 한도를 넘는 무리는 이름표를 다시
    -- 붙여 나눈다(PackGroup). 그 전에는 적은 쪽부터 한 줄에 이어 붙였다.
    local byCount, counts = {}, {}
    for _, entry in ipairs(session and BuildRows(session) or {}) do
        if entry.count > 0 or entry.present then
            local names = byCount[entry.count]
            if not names then
                names = {}
                byCount[entry.count] = names
                table.insert(counts, entry.count)
            end
            table.insert(names, entry.key)
        end
    end
    if #counts == 0 then
        Say(L.shareNothing)
        return
    end
    table.sort(counts, function(a, b)
        return a > b
    end)
    local lines = {}
    for _, count in ipairs(counts) do
        local label = count == 0 and L.shareNoLootLabel or string.format(L.shareCountLabel, count)
        PackGroup(label .. ": ", byCount[count], ", ", lines)
    end
    SendLines(lines, session.test)
end

local function InsertLink(link)
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        ChatFrameUtil.InsertLink(link)
    elseif ChatEdit_InsertLink then
        ChatEdit_InsertLink(link)
    end
end

-- 초기화: 새 기록을 만들지 않고 지금 기록의 득과 전리품 주사위를 지운다. 선입은 그대로 두고, 파티원은
-- 지금 그룹으로 다시 채운다. 지금 기록이 없으면 새로 시작한다. 2026-11-22 전에는 지금 기록을 보관하고
-- 새 기록을 시작해서, 던전에 들어오자마자 초기화하면 이전 기록에 빈 기록이 하나씩 쌓였다.
local function ResetSession()
    local session = db.session
    if not session then
        local mapID, name, kind = InstanceInfo()
        StartSession(mapID, name, kind)
        return
    end
    wipe(session.items)
    wipe(session.members)
    if session.rolls then
        wipe(session.rolls)              -- 전리품 주사위 창이 같은 표를 보고 있어서 새 표로 바꾸지 않는다
    end
    if session.trades then
        wipe(session.trades)             -- Trades.lua의 거래 기록
    end
    session.lastActive = time()
    UpdateRoster(session)
    viewIndex, scrollOffset = 0, 0
    ReleaseOrder()
    Say((session.mapName or L.beforeDungeon) .. ": " .. L.recordCleared)
    Refresh()
end

-- 2026-11-22 전의 초기화가 남긴 빈 기록을 불러올 때 한 번만 지운다. 입장 안내에서 곧바로 초기화를
-- 누르면 방금 시작한 기록이 득·선입·전리품 주사위 하나 없이 이전 기록으로 넘어가고, 같은 던전의 새
-- 기록이 몇 초 뒤(4~12초)에 시작됐다. 그런 기록만 고른다: 비어 있고, 바로 다음 기록이 같은 던전에서
-- 5분 안에 시작된 기록. 판정은 지우기 전 순서로 하고, 지우기는 오래된 쪽부터 한다(번호가 밀리지 않게).
local function DropResetTwins()
    if db.resetTwinsDropped then
        return
    end
    local function IsTwin(record, newer)
        local gap = newer and newer.started and record.started and newer.started - record.started
        return gap and gap >= 0 and gap <= 5 * 60
            and record.map ~= nil and newer.map == record.map
            and #(record.items or {}) == 0 and #(record.claims or {}) == 0 and #(record.rolls or {}) == 0
    end
    local newer, twins = db.session, {}
    for index, record in ipairs(db.history) do
        if IsTwin(record, newer) then
            table.insert(twins, index)
        end
        newer = record
    end
    for position = #twins, 1, -1 do
        table.remove(db.history, twins[position])
    end
    db.resetTwinsDropped = true
    if #twins > 0 then
        Say(string.format(L.twinsDropped, #twins))
    end
end

StaticPopupDialogs.LOOTCOUNT_NEW = {
    text = L.popupReset,
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        ResetSession()
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

-- 공지 버튼 메뉴: 득 현황, 선입, 그리고 다른 파일이 더한 항목(룰 공지). 2026-11-23 전에는 "공유"였다.
local function OpenShareMenu(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        ShareSummary()
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateButton(L.menuShareCounts, ShareSummary)
        root:CreateButton(L.menuShareClaims, function()
            ns.ShareClaims()
        end)
        for _, extra in ipairs(ns.shareMenu or {}) do
            root:CreateButton(L[extra.key], function()
                extra.func()           -- 돌려주는 값이 메뉴 동작으로 읽히지 않게 감싼다
            end)
        end
    end)
end

local function AskNew()
    if testSession then
        Say(L.testNoReset)
        return
    end
    StaticPopup_Show("LOOTCOUNT_NEW")
end

-- 지우기 확인 창. 무엇을 지울지는 data(함수)로 넘긴다.
StaticPopupDialogs.LOOTCOUNT_DELETE = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, action)
        if type(action) == "function" then
            action()
        end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    showAlert = true,
}

-- 보고 있는 기록을 묻고 나서 지운다. 다음 판 쪽이면 다음 판 선입을 모두 지운다.
-- 지금 기록을 지울 때 그 던전 안에서 그룹이면 바로 새 기록을 시작해 이어서 센다(입장 안내 없이).
local function AskDelete()
    if testSession then
        Say(L.testNoDelete)
        return
    end
    if viewIndex == -1 then
        local count = #db.nextClaims
        if count == 0 then
            Say(L.nothingToDelete)
            return
        end
        StaticPopup_Show("LOOTCOUNT_DELETE", string.format(L.popupDeleteNext, count), nil, function()
            wipe(db.nextClaims)
            viewIndex, scrollOffset = 0, 0
            ReleaseOrder()
            Say(L.nextClaimsDeleted)
            Refresh()
        end)
        return
    end
    local target = viewIndex == 0 and db.session or db.history[viewIndex]
    if not target then
        Say(L.nothingToDelete)
        return
    end
    local name = (target.mapName or L.beforeDungeon) .. "  ·  " .. date("%m/%d %H:%M", target.started or time())
    StaticPopup_Show("LOOTCOUNT_DELETE", string.format(L.popupDeleteRecord, name), nil, function()
        local current = db.session == target
        if current then
            db.session = nil
        else
            for index, session in ipairs(db.history) do
                if session == target then
                    table.remove(db.history, index)
                    break
                end
            end
        end
        Say(string.format(L.recordDeleted, name))
        viewIndex, scrollOffset = math.min(math.max(viewIndex, 0), #db.history), 0
        ReleaseOrder()
        local mapID, mapName, kind = InstanceInfo()
        if current and mapID and IsInGroup() then
            StartSession(mapID, mapName, kind)
        end
        Refresh()
    end)
end

-------------------------------------------------------------------------------
-- 창
-------------------------------------------------------------------------------
local rows = {}
local header = {}
local footer = {}

local function NewText(parent, size, r, g, b)
    local text = parent:CreateFontString(nil, "OVERLAY")
    text:SetFont(FONT, size, "")
    text:SetTextColor(r or 1, g or 1, b or 1)
    text:SetJustifyH("LEFT")
    text:SetWordWrap(false)
    return text
end

local function HideTooltip()
    GameTooltip:Hide()
end

-- 창 바탕과 1픽셀 테두리.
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

local function Divider(target, y)
    local divider = target:CreateTexture(nil, "BORDER")
    divider:SetColorTexture(0.3, 0.3, 0.32, 1)
    divider:SetPoint("TOPLEFT", target, "TOPLEFT", 8, y)
    divider:SetPoint("TOPRIGHT", target, "TOPRIGHT", -8, y)
    divider:SetHeight(1)
end

local function QualityColor(quality)
    local color = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[quality or 1]
    if color then
        return color.r, color.g, color.b
    end
    return 1, 1, 1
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
    -- 글이 버튼보다 길면(영어 등) 버튼을 넓힌다. 좁히지는 않는다.
    button:SetWidth(math.max(width, button.text:GetStringWidth() + 8))
    button:SetScript("OnClick", onClick)
    -- tooltip: 첫 줄은 제목, 나머지는 한 줄씩. 자동 줄바꿈을 쓰지 않아 낱말 중간에서 끊기지 않는다.
    if tooltip then
        button:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(tooltip[1], 1, 1, 1)
            for index = 2, #tooltip do
                GameTooltip:AddLine(tooltip[index], 0.8, 0.8, 0.8)
            end
            GameTooltip:Show()
        end)
        button:SetScript("OnLeave", HideTooltip)
    end
    return button
end

local function Scroll(delta)
    scrollOffset = scrollOffset - delta
    Refresh()
end

-- 손으로 고친 뒤에는 줄 순서를 붙잡아, 고친 줄이 마우스 밑에서 옮겨 가지 않게 한다.
-- 마우스가 창 밖으로 나가면 득 순서로 다시 정렬한다.
local function HoldOrder()
    if heldOrder or not (frame and frame:IsShown() and lastList) then
        return
    end
    heldOrder = {}
    for index, entry in ipairs(lastList) do
        heldOrder[entry.key] = index
    end
    frame:SetScript("OnUpdate", function(self)
        if not self:IsMouseOver() then
            ReleaseOrder()
            Refresh()
        end
    end)
end

local function Edited()
    HoldOrder()
    Refresh()
end

-- 선입 표시·해제(템 메뉴): 마지막에 한 것이 이기므로 손으로 정한 1득·0득을 지운다(2026-12-06).
-- 모의 시험: tests/LootCount/test_count_by_call.py (toggle_reserve)
local function ToggleExcluded(item)
    item.excluded = not item.excluded or nil
    item.manual = nil
    Edited()
end

local function ItemTooltip(owner, item)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local hyperlink = item.link:match("|H(item:[^|]+)|h")
    if hyperlink then
        GameTooltip:SetHyperlink(hyperlink)
    else
        GameTooltip:SetText(item.link)
    end
    GameTooltip:AddLine(" ")
    local reason = view.NoCountReason(item)
    if reason then
        local tip = view.REASON_TIPS[reason]
        local text = L[tip[1]]
        if reason == "grade" then
            text = text:format(L["gradeName" .. (db.raidMinQuality or MIN_QUALITY)] or "?")
        end
        GameTooltip:AddLine(text, tip[2], tip[3], tip[4])
        if reason == "held" then
            -- 보관 템은 넘긴 뒤(거래, 이긴 판, 보관 풀기)의 값을 늘 보인다. 템을 누르면 이 값이 바뀐다.
            local handOut = view.CountsUnheld(item) and L.tipHandOutCounts or L.tipHandOutNoCount
            GameTooltip:AddLine(handOut .. (item.manual ~= nil and L.tipByHand or ""), tip[2], tip[3], tip[4])
        end
    else
        GameTooltip:AddLine(L.tipCounts, 0.3, 1, 0.3)
        if item.manual == true then
            GameTooltip:AddLine(L.tipManualCount, 0.3, 1, 0.3)
        elseif view.CallOf(item) == "off" then
            GameTooltip:AddLine(L.tipOffspecCounts, 0.75, 0.5, 1)
        end
    end
    GameTooltip:AddLine(date("%H:%M", item.at) .. " " .. (item.via == "won" and L.wonByRoll or L.looted), 0.7, 0.7, 0.7)
    if ns.AddRollLines then
        ns.AddRollLines(GameTooltip, ViewedSession(), item)   -- GameRolls.lua: 누가 입찰·차비·포기를 골랐는지
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.tipItemClick, 0.5, 0.8, 1)
    GameTooltip:AddLine(L.tipItemModClick, 0.5, 0.8, 1)
    GameTooltip:Show()
end

local function OpenItemMenu(owner, item)
    local session = ViewedSession()
    if not (session and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(item.link)
        root:CreateButton(item.excluded and L.menuUnreserve or L.menuReserve, function()
            ToggleExcluded(item)
        end)
        -- 보관 풀기·붙이기(2026-12-03): 내 템, 자동 보관이 빠졌을 때. 보관을 풀어도 득은 부른 판과 클릭을 따른다.
        -- 공격대 기록에서 손으로 보관하면 내가 나눈 템(dist)으로도 친다(전리품 창을 못 읽어 보관이 빠진 템).
        -- 그렇게 붙인 dist(handDist)는 보관을 풀 때 뗀다(코드 검토 뒤: 잘못 눌렀다 풀어도 득이 그대로 돌아오게).
        -- 1득·0득은 템 클릭이 바꾼다(2026-12-06, 전에는 여기에 "득에서 빼기"와 "부특으로 표시"가 있었다).
        -- 모의 시험: tests/LootCount/test_raid_count.py (hold_mark, unhold_mark)
        if item.held then
            root:CreateButton(L.menuUnhold, function()
                item.held = nil
                if item.handDist then
                    item.dist, item.handDist = nil, nil
                end
                Edited()
            end)
        elseif item.owner == view.Me() then
            root:CreateButton(L.menuHold, function()
                item.held, item.wasHeld = true, true
                if item.raid and not item.dist then
                    item.dist, item.handDist = true, true
                end
                Edited()
            end)
        end
        local move = root:CreateButton(L.menuMove)
        for _, entry in ipairs(BuildRows(session)) do
            if entry.key ~= item.owner then
                move:CreateButton(ColoredName(entry.member, entry.key), function()
                    -- 거래로 옮길 때(Trades.lua MoveItems)와 같게: 보관을 지우고 받은 사람 선입과 맞춘다.
                    item.owner, item.held = entry.key, nil
                    MatchClaim(session, item)
                    Edited()
                end)
            end
        end
        root:CreateButton(L.menuDelete, function()
            for index, value in ipairs(session.items) do
                if value == item then
                    table.remove(session.items, index)
                    break
                end
            end
            -- 선입으로 맞춰진 템이었다면 그 선입을 다시 "아직"으로 돌린다.
            if item.claimed then
                for _, claim in ipairs(session.claims or {}) do
                    if claim.done and claim.id == item.id and claim.owner == item.owner then
                        claim.done = nil
                        break
                    end
                end
            end
            Edited()
        end)
    end)
end

-- 사람 메뉴(줄의 이름, 격자의 칸): 그 사람 템마다 "1득" 체크(2026-12-06). 격자 칸은 아이콘이 2개뿐이라
-- "+N"으로 숨은 템(공장 칸에 몰리는 보관 템 등)도 여기서 고친다. 보관 템의 체크는 넘길 때 쓸 값이다. 누르면 메뉴는
-- 열린 채 체크만 바뀐다. 그 아래 선입 적기. 템도 선입도 없는 사람은 목록에서 뺄 수 있다(잠깐 들어왔다 나간 공격대원 등).
view.MENU_ROWS = 20                   -- 템이 이보다 많으면 메뉴를 스크롤한다(Rolls.lua [부르기]와 같다)

local function OpenMemberMenu(owner, entry)
    local session = ViewedSession()
    if not (session and MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(ColoredName(entry.member, entry.key))
        if #entry.items > 0 then
            if #entry.items > view.MENU_ROWS and root.SetScrollMode then
                root:SetScrollMode(view.MENU_ROWS * 20)
            end
            root:CreateTitle(L.menuCountTitle)
            for _, item in ipairs(entry.items) do
                local label = item.link .. (item.held and ("  |cffff9f40" .. L.tagHeld .. "|r") or "")
                root:CreateCheckbox(label, function()
                    return view.CountsUnheld(item)
                end, function()
                    view.ToggleCount(item)
                    Edited()
                    return MenuResponse and MenuResponse.Refresh
                end)
            end
            root:CreateDivider()
        end
        root:CreateButton(L.menuAddReserve, function()
            ToggleClaims({ key = entry.key, name = entry.member.name or entry.key, class = entry.member.class })
        end)
        if #entry.items == 0 and #entry.claimList == 0 and not session.upcoming then
            root:CreateButton(L.menuRemoveMember, function()
                session.members[entry.key] = nil
                Edited()
            end)
        end
    end)
end

-- 선입 하나를 선입 칸에 불러와 고치게 한다(본 창의 선입 아이콘이나 선입 칸 목록을 누를 때).
-- 바꾼 뒤 Enter(저장)로 바꿔 적고, Esc로 그만둔다.
local function EditClaim(claim)
    ToggleClaims({ key = claim.owner, name = claim.name, class = claim.class })
    claimUI.editing = claim
    local text = claim.link or ""
    if claim.note then
        text = text ~= "" and (text .. " " .. claim.note) or claim.note
    end
    claimUI.box:SetText(text)
    claimUI.box:SetFocus()
    claimUI.box:HighlightText()
    RefreshClaims()
end

-- 선입 툴팁. hint는 맨 아래 조작 안내 한 줄.
local function ClaimTooltip(owner, claim, hint)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    local hyperlink = claim.link and claim.link:match("|H(item:[^|]+)|h")
    if hyperlink then
        GameTooltip:SetHyperlink(hyperlink)
        GameTooltip:AddLine(" ")
    else
        GameTooltip:SetText(L.noteTitle, 1, 1, 1)
    end
    GameTooltip:AddLine(string.format(L.reservedBy, claim.name or "?"), 1, 0.82, 0)
    if claim.note then
        GameTooltip:AddLine(claim.note, 0.85, 0.85, 0.85, true)
    end
    GameTooltip:AddLine(claim.done and L.reserveGot or L.reserveWaiting, 0.7, 0.7, 0.7)
    if hint then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(hint, 0.5, 0.8, 1)
    end
    GameTooltip:Show()
end

-- 아직 안 나온 선입 아이콘: 클릭하면 그 사람으로 선입 칸을 열고, 우클릭하면 지운다.
-- 선입이 여럿인 사람의 아이콘 툴팁: 선입 목록과 얻었는지.
local function ClaimListTooltip(owner, claims)
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(string.format(L.reserveListTitle, claims[1].name or "?", #claims), 1, 0.82, 0)
    for _, claim in ipairs(claims) do
        local what = claim.link or ("|cffd0d0d0" .. (claim.note or "?") .. "|r")
        if claim.link and claim.note then
            what = what .. "  |cffd0d0d0" .. claim.note .. "|r"
        end
        if claim.done then
            GameTooltip:AddDoubleLine(what, L.gotIt, 1, 1, 1, 0.3, 1, 0.3)
        else
            GameTooltip:AddDoubleLine(what, L.notYet, 1, 1, 1, 0.6, 0.6, 0.6)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(L.tipReserveList, 0.5, 0.8, 1)
    GameTooltip:Show()
end

-- 선입 아이콘: 하나면 클릭으로 고치고 우클릭으로 지운다. 여럿이면 클릭으로 선입 칸(목록)을 열고,
-- 우클릭 메뉴에서 지울 것을 고른다.
local function ClaimIconClick(self, mouseButton)
    local claim = self.claim
    local claims = self.claims or { claim }
    local session = ViewedSession()
    if mouseButton == "RightButton" then
        if not (session and MenuUtil and MenuUtil.CreateContextMenu) then
            return
        end
        MenuUtil.CreateContextMenu(self, function(_, root)
            if #claims > 1 then
                root:CreateTitle(string.format(L.reserveListTitle, claim.name or "?", #claims))
                for _, each in ipairs(claims) do
                    root:CreateButton(string.format(L.menuRemoveReserveOf, each.link or each.note or L.reserveWord),
                        function()
                            RemoveClaim(session, ClaimsOf(session), each)
                            Edited()
                        end)
                end
            else
                root:CreateTitle(claim.link or claim.note or L.reserveWord)
                root:CreateButton(L.menuRemoveReserve, function()
                    RemoveClaim(session, ClaimsOf(session), claim)
                    Edited()
                end)
            end
        end)
    elseif IsModifiedClick("CHATLINK") and claim.link then
        InsertLink(claim.link)
    elseif #claims > 1 then
        ToggleClaims({ key = claim.owner, name = claim.name, class = claim.class })
    else
        EditClaim(claim)
    end
end

local function IconClick(self, mouseButton)
    if self.claim then
        ClaimIconClick(self, mouseButton)
        return
    end
    local item = self.item
    if not item then
        return
    end
    if mouseButton == "RightButton" then
        OpenItemMenu(self, item)
    elseif IsModifiedClick("CHATLINK") then
        InsertLink(item.link)
    elseif IsModifiedClick("DRESSUP") and DressUpItemLink then
        DressUpItemLink(item.link)
    else
        -- 1득·0득 바꾸기(2026-12-06). 전에는 선입 표시였다(지금은 오른쪽 클릭 메뉴).
        view.ToggleCount(item)
        Edited()
        if GameTooltip:IsOwned(self) then
            ItemTooltip(self, item)
        end
    end
end

local function NewIcon(row, index)
    local button = CreateFrame("Button", nil, row)
    button:SetSize(ICON_SIZE, ICON_SIZE)
    button:SetPoint("LEFT", row, "LEFT", ICON_X + (index - 1) * (ICON_SIZE + 3), 0)
    button:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    button.border = button:CreateTexture(nil, "BACKGROUND")
    button.border:SetPoint("TOPLEFT", -1, 1)
    button.border:SetPoint("BOTTOMRIGHT", 1, -1)
    button.icon = button:CreateTexture(nil, "ARTWORK")
    button.icon:SetAllPoints()
    button.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    button.badge = button:CreateFontString(nil, "OVERLAY")
    button.badge:SetFont(FONT, 10, "OUTLINE")
    button.badge:SetPoint("BOTTOMRIGHT", 2, -2)
    button:SetScript("OnEnter", function(self)
        if self.item then
            ItemTooltip(self, self.item)
        elseif self.claims and #self.claims > 1 then
            ClaimListTooltip(self, self.claims)
        elseif self.claim then
            ClaimTooltip(self, self.claim, L.tipReserveIcon)
        end
    end)
    button:SetScript("OnLeave", HideTooltip)
    button:SetScript("OnClick", IconClick)
    button:EnableMouseWheel(true)
    button:SetScript("OnMouseWheel", function(_, delta)
        Scroll(delta)
    end)
    return button
end

local function RowEnter(self)
    local entry = self.entry
    if not entry then
        return
    end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(ColoredName(entry.member, entry.key))
    GameTooltip:AddLine(string.format(L.rowCount, entry.count) .. (entry.present and "" or ("  ·  " .. L.leftGroup)), 1, 0.82, 0)
    for _, item in ipairs(entry.items) do
        GameTooltip:AddLine(item.link .. view.Tag(item), 1, 1, 1)   -- 꼬리표: 선입, 도안, 보관, 득 뺌, 부특
    end
    for _, claim in ipairs(entry.claimList) do
        GameTooltip:AddLine(L.reserveWord .. "  " .. (claim.link or claim.note or "?")
            .. (claim.done and ("  |cff40ff40" .. L.gotIt .. "|r") or ("  |cff8f8f8f" .. L.notYet .. "|r")), 1, 0.82, 0)
    end
    GameTooltip:AddLine(L.tipRightClickMenu, 0.5, 0.8, 1)
    GameTooltip:Show()
end

local function NewRow(index)
    local row = CreateFrame("Frame", nil, frame)
    row:SetSize(WIDTH - 2 * view.INSET, ROW_HEIGHT)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", view.INSET, -view.ROWS_TOP - (index - 1) * ROW_HEIGHT)
    row.stripe = row:CreateTexture(nil, "BACKGROUND")
    row.stripe:SetAllPoints()
    row.stripe:SetColorTexture(1, 1, 1, 0.04)
    -- 번호(2026-12-06, 2026-12-07 파티 자리 번호로): 이름 칸 왼쪽. FillRow가 entry.number(지금 그룹의 자리 번호)를 쓴다.
    -- 12-07 "잘 안 보임"으로 밝고 한 단계 크게(11에서 12) 하고, 칸은 왼쪽 여백 쪽으로 넓혔다(이름 칸은 그대로).
    row.number = NewText(row, 12, view.NUMBER_GRAY, view.NUMBER_GRAY, view.NUMBER_GRAY)
    row.number:SetPoint("LEFT", row, "LEFT", view.ROW_NUM_X, 0)
    row.number:SetWidth(view.ROW_NUM_W)
    row.number:SetJustifyH("LEFT")             -- 2026-12-07 "숫자 정렬이 좀 안맞다?": 한 자리와 두 자리의 왼쪽 끝을 맞춘다
    row.name = NewText(row, 13)
    row.name:SetPoint("LEFT", row, "LEFT", view.ROW_NAME_X, 0)
    row.name:SetWidth(view.ROW_NAME_W)
    row.count = NewText(row, 13)
    row.count:SetPoint("LEFT", row, "LEFT", COUNT_X, 0)
    row.count:SetWidth(COUNT_WIDTH)
    row.count:SetJustifyH("RIGHT")
    -- 선입 아이콘 하나: 템 아이콘과 같은 동작(툴팁·클릭)을 쓰고, 크기와 자리만 다르다(득 수 바로 왼쪽).
    row.reserve = NewIcon(row, 1)
    row.reserve:SetSize(RESERVE_SIZE, RESERVE_SIZE)
    row.reserve:ClearAllPoints()
    row.reserve:SetPoint("RIGHT", row, "LEFT", RESERVE_RIGHT, 0)
    row.reserve:Hide()
    row.icons = {}
    for slot = 1, MAX_ICONS do
        row.icons[slot] = NewIcon(row, slot)
    end
    row.more = NewText(row, 11, 0.7, 0.7, 0.7)
    row.more:SetPoint("LEFT", row, "LEFT", ICON_X + MAX_ICONS * (ICON_SIZE + 3), 0)
    row.moreNeed = NewText(row, 11, 0.7, 0.7, 0.7)       -- 입찰·차비 칸이 넘칠 때 "+N"(자리는 FillRow에서)
    row.moreGreed = NewText(row, 11, 0.7, 0.7, 0.7)
    row:EnableMouse(true)
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnMouseUp", function(self, mouseButton)
        if mouseButton == "RightButton" and self.entry then
            OpenMemberMenu(self, self.entry)
        end
    end)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta)
        Scroll(delta)
    end)
    return row
end

-- 템을 무엇으로 얻었는지: GameRolls.lua가 찾아 준 게임 주사위 결과("need", "greed", "transmog", "de").
-- 찾으면 템에 적어 둔다(다음부터 바로 쓰고, 지난 기록에서도 보이게).
local function ItemChoice(session, item)
    if item.choice == nil and ns.ItemChoice then
        item.choice = ns.ItemChoice(session, item)
    end
    return item.choice
end

-- 차비 칸에 넣을 선택: 차비, 형상변환, 마력 추출. 입찰로 얻었거나 모르는 템(전리품 담당자 등)은 입찰 칸.
local function GreedLike(choice)
    return choice == "greed" or choice == "transmog" or choice == "de"
end

local function FillRow(row, entry, index, session, split)
    row.entry = entry
    -- 노란 칸(그룹에 있는 0득, 다음 판은 아직 선입 없음)이 줄무늬보다 먼저다(2026-11-23 개편).
    local flagged = view.Flagged(entry, session)
    if flagged then
        row.stripe:SetColorTexture(1, 0.82, 0, 0.10)
        row.stripe:Show()
    else
        row.stripe:SetColorTexture(1, 1, 1, 0.04)
        row.stripe:SetShown(index % 2 == 0)
    end
    row.number:SetText(entry.number or "")      -- 지금 그룹의 자리 번호(없으면 빈칸, BuildRows)
    row.name:SetText(ColoredName(entry.member, entry.key))
    row.name:SetAlpha(entry.present and 1 or 0.45)
    row.count:SetText(view.CountText(entry, session, flagged))
    -- 선입: 득 수 바로 왼쪽에 아이콘 하나(view.FillReserve, 격자 칸과 같이 쓴다).
    view.FillReserve(row.reserve, entry.claimList)
    -- 얻은 템: 득 수 오른쪽에. 게임 주사위 기록이 있으면(split) 입찰 칸과 차비 칸으로 나누고, 칸이 넘치면
    -- 마지막 자리에 "+N"을 쓴다. 기록이 없으면 한 줄에 8개, 넘치면 끝에 "+N". 득은 두 칸 모두 센다.
    -- 선입 템과 도안은 흐리게(득에서 빠짐).
    local needItems, greedItems = {}, {}
    for _, item in ipairs(entry.items) do
        if split and GreedLike(ItemChoice(session, item)) then
            table.insert(greedItems, item)
        else
            table.insert(needItems, item)
        end
    end
    local placed = {}
    local function Place(items, x, capacity, moreText)
        local shown = #items
        if shown > capacity then
            shown = moreText and capacity - 1 or capacity
        end
        for slot = 1, shown do
            table.insert(placed, { item = items[slot], x = x + (slot - 1) * (ICON_SIZE + 3) })
        end
        if moreText then
            moreText:ClearAllPoints()
            moreText:SetPoint("LEFT", row, "LEFT", x + shown * (ICON_SIZE + 3) + 2, 0)
            moreText:SetText(#items > shown and ("+" .. (#items - shown)) or "")
        end
    end
    if split then
        Place(needItems, ICON_X, COLUMN_SLOTS, row.moreNeed)
        Place(greedItems, GREED_X, COLUMN_SLOTS, row.moreGreed)
        row.more:SetText("")
    else
        Place(needItems, ICON_X, MAX_ICONS, nil)
        row.moreNeed:SetText("")
        row.moreGreed:SetText("")
        local extra = #needItems - MAX_ICONS
        row.more:SetText(extra > 0 and ("+" .. extra) or "")
    end
    for slot, button in ipairs(row.icons) do
        local spot = placed[slot]
        local item = spot and spot.item
        button.item, button.claim = item, nil
        if item then
            button:ClearAllPoints()
            button:SetPoint("LEFT", row, "LEFT", spot.x, 0)
            button.icon:SetTexture(item.icon or 134400)
            button.icon:SetDesaturated(not Counts(item))      -- 흐린 아이콘 = 득으로 안 셈(view.NoCountReason)
            button.border:SetColorTexture(QualityColor(item.quality))
            button.badge:SetText(view.Badge(item, false))     -- 줄에는 차비 칸이 따로 있다
            button:SetAlpha(1)
            button:Show()
        else
            button:Hide()
        end
    end
end

-------------------------------------------------------------------------------
-- 본 창 개편(2026-11-23): 노란 칸, 격자 칸, 위쪽 … 메뉴. 설계: docs\plans\2026-11-23-main-window-redesign-design.md
-------------------------------------------------------------------------------
-- 노란 칸: 그룹에 있는데 0득인 사람(다음 판에서는 아직 선입을 안 적은 사람). 예전 무득자 줄과 같은 기준.
function view.Flagged(entry, session)
    if not entry.present then
        return false
    end
    if session.upcoming then
        return #entry.claimList == 0
    end
    return entry.count == 0
end

-- 득 수 글: 0득은 노란 칸이면 금색, 아니면(나간 사람, 다음 판) 회색.
function view.CountText(entry, session, flagged)
    local text = string.format(L.countCell, entry.count)
    if entry.count == 0 then
        local color = (flagged and not session.upcoming) and "|cffffd100" or "|cff8f8f8f"
        return color .. text .. "|r"
    end
    return text
end

-- 선입 아이콘 하나: 하나면 그 템을, 여럿이면 아직 안 나온 첫 선입(다 나왔으면 마지막 것)을 보이고 수를
-- 붙인다. 마우스를 올리면 목록이 나온다. 아직 안 나온 것이 있으면 흐리게(금색 테두리), 다 얻었으면
-- 또렷하게(초록 테두리). 줄과 격자 칸이 같이 쓴다.
function view.FillReserve(reserveIcon, reserves)
    if #reserves == 0 then
        reserveIcon.claim, reserveIcon.claims = nil, nil
        reserveIcon:Hide()
        return
    end
    local shown
    for _, claim in ipairs(reserves) do
        if not claim.done then
            shown = claim
            break
        end
    end
    local pending = shown ~= nil
    shown = shown or reserves[#reserves]
    reserveIcon.item, reserveIcon.claim, reserveIcon.claims = nil, shown, reserves
    reserveIcon.icon:SetTexture(ClaimIcon(shown))
    reserveIcon.icon:SetDesaturated(pending)
    if pending then
        reserveIcon.border:SetColorTexture(1, 0.82, 0, 1)
    else
        reserveIcon.border:SetColorTexture(0.3, 1, 0.3, 1)
    end
    reserveIcon.badge:SetText(#reserves > 1 and ("|cffffd100" .. #reserves .. "|r") or "")
    reserveIcon:SetAlpha(pending and 0.75 or 1)
    reserveIcon:Show()
end

-- 격자 칸 하나(11명부터): 번호 | 이름 | 선입 아이콘 | 득 | 템 아이콘 2개 | +N. 마우스·클릭 동작은 줄과 같다
-- (올리면 그 사람의 템과 선입, 우클릭은 사람 메뉴, 아이콘 클릭은 1득·0득 바꾸기, 아이콘 우클릭은 템 메뉴).
-- index 1~20은 왼쪽 칸, 21~40은 오른쪽 칸. 처음 쓸 때 만든다.
function view.NewCell(index)
    local column = index > view.GRID_ROWS and 2 or 1
    local cell = CreateFrame("Frame", nil, frame)
    cell.line = (index - 1) % view.GRID_ROWS + 1
    cell:SetSize(view.CELL_W, view.GRID_ROW)
    cell:SetPoint("TOPLEFT", frame, "TOPLEFT", view.INSET + (column - 1) * (view.CELL_W + view.GRID_GAP),
        -view.ROWS_TOP - (cell.line - 1) * view.GRID_ROW)
    cell.back = cell:CreateTexture(nil, "BACKGROUND")
    cell.back:SetAllPoints()
    -- 지금 그룹의 자리 번호(view.FillCell이 쓴다). 2026-12-07 밝고 한 단계 크게(10에서 11).
    cell.number = NewText(cell, 11, view.NUMBER_GRAY, view.NUMBER_GRAY, view.NUMBER_GRAY)
    cell.number:SetPoint("LEFT", cell, "LEFT", view.CELL_NUM_X, 0)
    cell.number:SetWidth(view.CELL_NUM_W)
    cell.number:SetJustifyH("LEFT")            -- 왼쪽 맞춤(줄과 같다)
    cell.name = NewText(cell, 12)
    cell.name:SetPoint("LEFT", cell, "LEFT", view.CELL_NAME_X, 0)
    cell.name:SetWidth(view.CELL_NAME_W)
    cell.count = NewText(cell, 12)
    cell.count:SetPoint("LEFT", cell, "LEFT", view.CELL_COUNT_X, 0)
    cell.count:SetWidth(view.CELL_COUNT_W)
    cell.count:SetJustifyH("RIGHT")
    cell.reserve = NewIcon(cell, 1)
    cell.reserve:SetSize(view.CELL_ICON, view.CELL_ICON)
    cell.reserve:ClearAllPoints()
    cell.reserve:SetPoint("LEFT", cell, "LEFT", view.CELL_RES_X, 0)
    cell.reserve:Hide()
    cell.icons = {}
    for slot = 1, view.CELL_ICONS do
        local icon = NewIcon(cell, slot)
        icon:SetSize(view.CELL_ICON, view.CELL_ICON)
        icon:ClearAllPoints()
        icon:SetPoint("LEFT", cell, "LEFT", view.CELL_ICON_X + (slot - 1) * (view.CELL_ICON + 2), 0)
        cell.icons[slot] = icon
    end
    cell.more = NewText(cell, 10, 0.7, 0.7, 0.7)
    -- "+N"은 템 아이콘 바로 뒤(2026-12-06 전에는 자리를 잡지 않아 보이지 않았다).
    cell.more:SetPoint("LEFT", cell, "LEFT", view.CELL_ICON_X + view.CELL_ICONS * (view.CELL_ICON + 2), 0)
    cell.more:SetWidth(view.CELL_MORE_W)
    cell:EnableMouse(true)
    cell:SetScript("OnEnter", RowEnter)
    cell:SetScript("OnLeave", HideTooltip)
    cell:SetScript("OnMouseUp", function(self, mouseButton)
        if mouseButton == "RightButton" and self.entry then
            OpenMemberMenu(self, self.entry)
        end
    end)
    cell:EnableMouseWheel(true)
    cell:SetScript("OnMouseWheel", function(_, delta)
        Scroll(delta)
    end)
    return cell
end

-- 칸의 템 아이콘: 2개까지(view.CELL_ICONS), 넘치면 +N. 표시는 선입("선") > 도안("도") > 차비("차", 게임 주사위 기록이
-- 있을 때). 흐린 아이콘은 득으로 안 세는 템(선입·도안)이다(줄과 같다).
function view.FillIcons(cell, entry, session, split)
    local items = entry.items
    for slot, button in ipairs(cell.icons) do
        local item = items[slot]
        button.item, button.claim, button.claims = item, nil, nil
        if item then
            button.icon:SetTexture(item.icon or 134400)
            button.icon:SetDesaturated(not Counts(item))
            button.border:SetColorTexture(QualityColor(item.quality))
            button.badge:SetText(view.Badge(item, split and GreedLike(ItemChoice(session, item))))
            button:Show()
        else
            button:Hide()
        end
    end
    cell.more:SetText(#items > view.CELL_ICONS and ("+" .. (#items - view.CELL_ICONS)) or "")
end

function view.FillCell(cell, entry, session, split)
    cell.entry = entry
    local flagged = view.Flagged(entry, session)
    if flagged then
        cell.back:SetColorTexture(1, 0.82, 0, 0.10)
    else
        cell.back:SetColorTexture(1, 1, 1, cell.line % 2 == 0 and 0.04 or 0)
    end
    cell.number:SetText(entry.number or "")     -- 지금 그룹의 자리 번호(없으면 빈칸, BuildRows)
    cell.name:SetText(ColoredName(entry.member, entry.key))
    cell.name:SetAlpha(entry.present and 1 or 0.45)
    cell.count:SetText(view.CountText(entry, session, flagged))
    view.FillReserve(cell.reserve, entry.claimList)
    view.FillIcons(cell, entry, session, split)
    cell:Show()
end

function view.HideCells()
    for _, cell in pairs(view.cells) do
        cell.entry = nil
        cell:Hide()
    end
    if view.columnRule then
        view.columnRule:Hide()
    end
    if view.track then
        view.track:Hide()
        view.thumb:Hide()
    end
end

-- 격자를 채우고 보이는 줄 수를 돌려준다. 정렬 순서(파티 순서 또는 득 적은 순)로 왼쪽 칸 위에서 아래, 이어서 오른쪽 칸.
-- 40명이 넘으면(줄이 20을 넘으면) 휠로 두 칸을 함께 내리고, 오른쪽에 스크롤 표시를 보인다.
function view.FillGrid(list, session, split)
    local total = math.ceil(#list / 2)
    local visible = math.min(total, view.GRID_ROWS)
    view.columnRule:SetHeight(math.max(visible, 1) * view.GRID_ROW)
    view.columnRule:SetShown(visible > 0)
    scrollOffset = math.max(0, math.min(scrollOffset, total - visible))
    for index = 1, view.GRID_ROWS * 2 do
        local line = (index - 1) % view.GRID_ROWS + 1
        local entry
        if line <= visible then
            entry = list[(index > view.GRID_ROWS and total or 0) + scrollOffset + line]
        end
        local cell = view.cells[index]
        if entry then
            cell = cell or view.NewCell(index)
            view.cells[index] = cell
            view.FillCell(cell, entry, session, split)
        elseif cell then
            cell.entry = nil
            cell:Hide()
        end
    end
    if total > view.GRID_ROWS then
        local height = view.GRID_ROWS * view.GRID_ROW
        local thumbHeight = math.max(12, math.floor(height * view.GRID_ROWS / total))
        view.track:SetHeight(height)          -- 템 목록(골팟)과 높이가 달라 그릴 때마다 맞춘다
        view.thumb:SetHeight(thumbHeight)
        view.thumb:ClearAllPoints()
        view.thumb:SetPoint("TOP", view.track, "TOP", 0,
            -(height - thumbHeight) * scrollOffset / (total - view.GRID_ROWS))
        view.track:Show()
        view.thumb:Show()
    else
        view.track:Hide()
        view.thumb:Hide()
    end
    return visible
end

view.NUM_HEAD_SHIFT = -4          -- "번호" 머리글은 숫자보다 이만큼 왼쪽에서 시작한다(격자의 "이름" 머리글과 붙지 않게)

-- 머리글을 누른 뒤의 정렬과 방향: 지금 정렬의 머리글을 다시 누르면 방향만 바꾸고, 다른 머리글이면 그 정렬의 바른
-- 방향이다. 모의 시험: tests/LootCount/test_member_sort.py (next_sort)
function view.NextSort(mode, desc, clicked)
    if (mode or "party") == clicked then
        return clicked, not desc
    end
    return clicked, false
end

function view.ClickSort(clicked)
    local mode, desc = view.NextSort(db.memberSort, db.memberSortDesc == true, clicked)
    db.memberSort, db.memberSortDesc = mode, desc or nil
    ReleaseOrder()
    Refresh()
end

-- 머리글 글 위에 겹치는 누름 단추(번호·이름·획득). 글이 숨으면 view.PaintSortLabels가 단추도 숨긴다.
-- 옆 머리글 단추와 겹치지 않게 좌우는 1px만 넓힌다. 끌면 창이 움직인다(창의 끌기를 그대로 쓴다).
function view.SortButton(label, mode)
    local button = CreateFrame("Button", nil, frame)
    button:SetPoint("TOPLEFT", label, "TOPLEFT", -1, 3)
    button:SetPoint("BOTTOMRIGHT", label, "BOTTOMRIGHT", 1, -3)
    button.label, button.mode = label, mode
    button:SetScript("OnClick", function()
        view.ClickSort(mode)
    end)
    button:RegisterForDrag("LeftButton")
    button:SetScript("OnDragStart", function()
        frame:GetScript("OnDragStart")(frame)
    end)
    button:SetScript("OnDragStop", function()
        frame:GetScript("OnDragStop")(frame)
    end)
    button:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText(L.tipSort[1], 1, 1, 1)
        for index = 2, #L.tipSort do
            GameTooltip:AddLine(L.tipSort[index], 0.8, 0.8, 0.8)
        end
        GameTooltip:Show()
    end)
    button:SetScript("OnLeave", HideTooltip)
    header.sorts = header.sorts or {}
    table.insert(header.sorts, button)
end

-- 지금 정렬 중인 머리글은 금색, 나머지는 회색. 골팟 화면(템 목록)에서는 누를 수 없다.
function view.PaintSortLabels(gold)
    local active = db.memberSort or "party"
    for _, button in ipairs(header.sorts or {}) do
        local on = not gold and button.mode == active
        button.label:SetTextColor(on and 1 or 0.55, on and 0.82 or 0.55, on and 0 or 0.55)
        button:SetShown(not gold and button.label:IsShown())
    end
end

-- 번호·이름 머리글 자리(x는 줄이나 칸 왼쪽 끝). 칸이 없으면 숨긴다.
function view.PlaceNameLabels(number, name, x, numX, nameX)
    local y = -HEADER_HEIGHT + 5
    number:ClearAllPoints()
    name:ClearAllPoints()
    if not x then
        number:Hide()
        name:Hide()
        return
    end
    number:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", x + numX + view.NUM_HEAD_SHIFT, y)
    name:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", x + nameX, y)
    number:Show()
    name:Show()
end

-- 칸 이름 줄: 줄 모양은 번호 · 이름 · 선입 · 획득(게임 주사위 기록이 있으면 입찰 · 차비), 격자는 칸마다 번호 · 이름 ·
-- 선입 · 획득. 번호·이름·획득(입찰)을 누르면 정렬한다(2026-12-07). 골팟 화면은 템 · 산 사람 · 그 거래의 골드.
function view.PlaceLabels(grid, split, gold)
    local y = -HEADER_HEIGHT + 5
    header.colReserve:ClearAllPoints()
    header.colItems:ClearAllPoints()
    header.colReserve:Show()
    header.colItems:Show()
    local right = view.INSET + view.CELL_W + view.GRID_GAP
    if gold then
        view.PlaceNameLabels(header.colNumber, header.colName, nil)
        view.PlaceNameLabels(header.colNumber2, header.colName2, nil)
    elseif grid then
        view.PlaceNameLabels(header.colNumber, header.colName, view.INSET, view.CELL_NUM_X, view.CELL_NAME_X)
        view.PlaceNameLabels(header.colNumber2, header.colName2, right, view.CELL_NUM_X, view.CELL_NAME_X)
    else
        view.PlaceNameLabels(header.colNumber, header.colName, view.INSET, view.ROW_NUM_X, view.ROW_NAME_X)
        view.PlaceNameLabels(header.colNumber2, header.colName2, nil)
    end
    if gold then
        -- 골팟 화면(템 기준): 템 · 산 사람 · 그 거래의 골드(오른쪽 끝에 맞춤)
        header.colItems:SetText(L.colItem)
        header.colReserve:SetText(L.colBuyer)
        header.colItems:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + view.BOARD_LINK_X, y)
        header.colReserve:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + view.BOARD_WHO_X, y)
        header.colGreed:ClearAllPoints()
        header.colGreed:SetPoint("BOTTOMRIGHT", frame, "TOPLEFT", view.INSET + view.BOARD_PRICE_X + view.BOARD_PRICE_W, y)
        header.colGreed:SetText(L.colTradeGold)
        header.colGreed:Show()
        header.colItems2:Hide()
        header.colReserve2:Hide()
        view.PaintSortLabels(gold)
        return
    end
    header.colReserve:SetText(L.colReserve)  -- 골팟 화면이 바꾼 글과 자리를 되돌린다
    header.colReserve2:SetText(L.colReserve)
    header.colGreed:ClearAllPoints()
    header.colGreed:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + GREED_X, y)
    header.colGreed:SetText(L.colGreed)
    if grid then
        header.colItems:SetText(L.colItems)
        header.colReserve:SetPoint("BOTTOM", frame, "TOPLEFT", view.INSET + view.CELL_RES_X + view.CELL_ICON / 2, y)
        header.colItems:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + view.CELL_ICON_X, y)
        header.colReserve2:ClearAllPoints()
        header.colReserve2:SetPoint("BOTTOM", frame, "TOPLEFT", right + view.CELL_RES_X + view.CELL_ICON / 2, y)
        header.colItems2:ClearAllPoints()
        header.colItems2:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", right + view.CELL_ICON_X, y)
        header.colItems2:SetText(L.colItems)
        header.colGreed:Hide()
        header.colReserve2:Show()
        header.colItems2:Show()
    else
        header.colItems:SetText(split and L.colNeed or L.colItems)
        header.colReserve:SetPoint("BOTTOM", frame, "TOPLEFT", view.INSET + RESERVE_RIGHT - RESERVE_SIZE / 2, y)
        header.colItems:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + ICON_X, y)
        header.colGreed:SetShown(split)
        header.colReserve2:Hide()
        header.colItems2:Hide()
    end
    view.PaintSortLabels(gold)
end

-- 위쪽 … 메뉴: 새 판 시작(던전 밖에서만, 2026-12-07), 지금 기록 초기화, 보는 기록 삭제, 그리고 다른
-- 창 열기(2026-11-23 전에는 초기화·삭제가 위쪽 단추였다). 창 이름은 그 창의 제목 글을 쓴다(다른 파일이 더한 글).
function view.OpenMore(owner)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        -- 사람 목록 정렬은 2026-12-07부터 머리글을 눌러 고른다(view.ClickSort).
        if not IsInInstance() then
            root:CreateButton(L.menuNewRecord, function()   -- 모집 중에 쓰는 새 판(2026-12-07)
                view.NewRecord()
            end)
        end
        root:CreateButton(L.menuResetRecord, function()
            AskNew()
        end)
        root:CreateButton(L.menuDeleteRecord, function()
            AskDelete()
        end)
        root:CreateDivider()
        root:CreateTitle(L.menuWindows)
        local windows = {
            { L.reserves, ToggleClaims }, { L.PO_TITLE, ns.TogglePayout }, { L.ROLL_TITLE, ns.ToggleRolls },
            { L.LR_TITLE, ns.ToggleLootRolls }, { L.ML_TITLE, ns.ToggleMasterLoot },
        }
        for _, window in ipairs(windows) do
            local label, open = window[1], window[2]
            if label and open then
                root:CreateButton(label, function()
                    open()
                end)
            end
        end
    end)
end


-------------------------------------------------------------------------------
-- 골팟 화면(2026-11-23 개편 3단계, 템 기준): 같은 기록을 템 목록으로 보여 준다. 룰은 바뀌지 않는다(모두
-- 포기하고 공장이 다 가져간 뒤 경매해서 거래로 넘기는 판도 같은 기록이다). 위에서부터 아직 안 넘긴 템(공장 몫,
-- 다음에 경매할 템), 판 템(최근 거래부터: 산 사람과 그 거래의 골드), 그 밖의 템(주사위로 바로 가져간 템 등).
-- 템을 거래로 넘기면 Trades.lua가 받은 사람 몫으로 옮기고 그 거래를 item.sale에 적는다. 거래 순서(T-Raid식)
-- 목록은 정산 창에 있고, 골팟으로 바꾸면 그 창이 옆에 붙는다. 사람 기준 골팟 칸은 2026-11-23 사용자와
-- 비교한 뒤 이것으로 바꿨다(할 일인 안 넘긴 템과 템값이 바로 보이는 쪽).
-------------------------------------------------------------------------------
function view.Me()
    return KeyOf(UnitName("player"))
end

function view.Money(copper)
    if ns.TradeMoney then
        return ns.TradeMoney(copper)
    end
    return tostring(math.floor((copper or 0) / 10000))
end

-- 값 칸 금액: 칸 이름이 "그 거래의 골드"라 숫자만 쓴다("1,200"). 1골드가 안 되면 "50실버"처럼.
-- ("1,200골드"는 2002.ttf 12pt로 59px다.)
function view.PaidMoney(copper)
    local gold = math.floor((copper or 0) / 10000)
    if gold < 1 then
        return view.Money(copper)
    end
    local text = tostring(gold):reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (text:gsub("^,", ""))
end

-- 사람마다 낸 골드(그 사람에게서 받은 거래 골드, 정산에서 뺀 거래는 빼고).
function view.GoldInfo(session)
    local info = { paid = {} }
    for _, trade in ipairs(session.trades or {}) do
        if trade.who and not trade.excluded then
            info.paid[trade.who] = (info.paid[trade.who] or 0) + (trade.got or 0)
        end
    end
    return info
end

-- 목록 줄: { head = 글, r, g, b } 또는 { item = 템, group = "unsold"|"sold"|"other" }. 안 넘긴 템 수도 돌려준다.
-- 판 템은 최근 거래부터, 같은 거래 안에서는 떨어진 순서(기록 순서)대로.
function view.BoardLines(session, me)
    local unsold, sold, other = {}, {}, {}
    for index, item in ipairs(session.items or {}) do
        if item.owner == me then
            table.insert(unsold, item)
        elseif item.sale then
            table.insert(sold, { item = item, index = index })
        else
            table.insert(other, item)
        end
    end
    table.sort(sold, function(a, b)
        local saleA, saleB = a.item.sale, b.item.sale
        if (saleA.at or 0) ~= (saleB.at or 0) then
            return (saleA.at or 0) > (saleB.at or 0)
        end
        if (saleA.seq or 0) ~= (saleB.seq or 0) then
            return (saleA.seq or 0) > (saleB.seq or 0)
        end
        return a.index < b.index
    end)
    local lines = {}
    local function Head(text, r, g, b)
        table.insert(lines, { head = text, r = r, g = g, b = b })
    end
    if #unsold > 0 then
        Head(string.format(L.boardUnsold, #unsold), 1, 0.82, 0)
        for _, item in ipairs(unsold) do
            table.insert(lines, { item = item, group = "unsold" })
        end
    end
    if #sold > 0 then
        Head(string.format(L.boardSold, #sold), 0.7, 0.7, 0.7)
        for _, pair in ipairs(sold) do
            table.insert(lines, { item = pair.item, group = "sold" })
        end
    end
    if #other > 0 then
        Head(string.format(L.boardOther, #other), 0.7, 0.7, 0.7)
        for _, item in ipairs(other) do
            table.insert(lines, { item = item, group = "other" })
        end
    end
    if #lines == 0 then
        Head(L.boardEmpty, 0.6, 0.6, 0.6)
    end
    return lines, #unsold
end

-- 값 칸: 판 템은 그 거래의 골드(같이 판 템이 있으면 수), 같은 거래의 둘째 템부터 "같은 거래". 그 거래에 골드가
-- 없으면 산 사람이 다른 거래로 냈는지에 따라 "따로 냄" 또는 빨간 "미납?"(둘째 값 true). 안 넘긴 템은 "경매 전".
function view.BoardPrice(item, info, me)
    if item.owner == me then
        return "|cffffd100" .. L.boardBefore .. "|r"
    end
    local sale = item.sale
    if not sale then
        return "|cff8f8f8f-|r"
    end
    if not sale.first then
        return "|cff8f8f8f" .. L.boardSameTrade .. "|r"
    end
    if (sale.gold or 0) > 0 then
        local text = view.PaidMoney(sale.gold)
        if (sale.count or 1) > 1 then
            text = string.format(L.boardBundle, text, sale.count)
        end
        return "|cff9fe1cb" .. text .. "|r"
    end
    if (info.paid[sale.who] or 0) > 0 then
        return "|cff8f8f8f" .. L.boardPaidElsewhere .. "|r"
    end
    return "|cffff6060" .. L.goldUnpaid .. "|r", true
end

-- 템 목록 줄 하나: 시간 | 아이콘 | 템 | 산 사람 | 값. 마우스를 올리면 템 툴팁과 산 사람 요약, Shift+클릭은
-- 채팅에 링크, Ctrl+클릭은 미리보기, 우클릭은 본 창의 템 메뉴(다른 사람에게 옮기기, 기록에서 지우기 등).
function view.NewBoardRow(index)
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(WIDTH - 2 * view.INSET, view.BOARD_ROW)
    row:SetPoint("TOPLEFT", frame, "TOPLEFT", view.INSET, -view.ROWS_TOP - (index - 1) * view.BOARD_ROW)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row.back = row:CreateTexture(nil, "BACKGROUND")
    row.back:SetAllPoints()
    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    row.head = NewText(row, 11)
    row.head:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 4, 5)   -- 묶음 제목은 줄 아래쪽에 붙여 위를 띄운다
    row.head:SetWidth(WIDTH - 2 * view.INSET - 8)
    row.rule = row:CreateTexture(nil, "ARTWORK")              -- 묶음 제목 밑줄
    row.rule:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 1)
    row.rule:SetPoint("BOTTOMRIGHT", row, "BOTTOMRIGHT", 0, 1)
    row.rule:SetHeight(1)
    row.rule:SetColorTexture(1, 1, 1, 0.08)
    row.time = NewText(row, 10, 0.6, 0.6, 0.6)
    row.time:SetPoint("LEFT", row, "LEFT", view.BOARD_TIME_X, 0)
    row.time:SetWidth(34)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(14, 14)
    row.icon:SetPoint("LEFT", row, "LEFT", view.BOARD_ICON_X, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.link = NewText(row, 12)
    row.link:SetPoint("LEFT", row, "LEFT", view.BOARD_LINK_X, 0)
    row.link:SetWidth(view.BOARD_LINK_W)
    row.who = NewText(row, 12)
    row.who:SetPoint("LEFT", row, "LEFT", view.BOARD_WHO_X, 0)
    row.who:SetWidth(view.BOARD_WHO_W)
    row.price = NewText(row, 12)
    row.price:SetPoint("LEFT", row, "LEFT", view.BOARD_PRICE_X, 0)
    row.price:SetWidth(view.BOARD_PRICE_W)
    row.price:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self)
        view.BoardTooltip(self)
    end)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnClick", function(self, mouseButton)
        local item = self.item
        if not item then
            return
        end
        if mouseButton == "RightButton" then
            OpenItemMenu(self, item)
        elseif IsModifiedClick("CHATLINK") then
            InsertLink(item.link)
        elseif IsModifiedClick("DRESSUP") and DressUpItemLink then
            DressUpItemLink(item.link)
        end
    end)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta)
        Scroll(delta)
    end)
    return row
end

function view.FillBoardRow(row, line, index, session, info, me)
    row.item = line.item
    row:EnableMouse(line.item ~= nil)
    if line.head then
        row.head:SetText(line.head)
        row.head:SetTextColor(line.r or 1, line.g or 1, line.b or 1)
        row.rule:Show()
        row.time:SetText("")
        row.icon:Hide()
        row.link:SetText("")
        row.who:SetText("")
        row.price:SetText("")
        row.back:SetColorTexture(1, 1, 1, 0)
        row:Show()
        return
    end
    local item = line.item
    row.head:SetText("")
    row.rule:Hide()
    row.icon:SetTexture(item.icon or 134400)
    row.icon:Show()
    row.link:SetText(item.link or "?")
    local price, unpaid = view.BoardPrice(item, info, me)
    row.price:SetText(price)
    if line.group == "sold" then
        local sale = item.sale
        row.time:SetText(date("%H:%M", sale.at or 0))
        row.who:SetText(ColoredName(session.members[sale.who] or { name = sale.who }, sale.who))
    elseif line.group == "other" then
        row.time:SetText("")
        row.who:SetText(ColoredName(session.members[item.owner] or { name = item.owner }, item.owner))
    else
        row.time:SetText("")
        row.who:SetText("")
    end
    if unpaid then
        row.back:SetColorTexture(1, 0.3, 0.3, 0.12)
    elseif line.group == "unsold" then
        row.back:SetColorTexture(1, 0.82, 0, 0.08)
    else
        row.back:SetColorTexture(1, 1, 1, index % 2 == 0 and 0.04 or 0)
    end
    row:Show()
end

-- 템 목록 툴팁: 그 템의 툴팁 아래에 안 넘긴 템이면 "경매 전", 판 템이면 산 사람이 가진 템 수와 낸 골드.
function view.BoardTooltip(row)
    local item = row.item
    if not item then
        return
    end
    local session, info, me = view.goldSession, view.goldInfo, view.Me()
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    local hyperlink = type(item.link) == "string" and item.link:match("|H(item:[^|]+)|h")
    if hyperlink then
        GameTooltip:SetHyperlink(hyperlink)
    else
        GameTooltip:SetText(item.link or "?")
    end
    if session and info then
        if item.owner == me then
            GameTooltip:AddLine(L.boardTipBefore, 1, 0.82, 0)
        elseif item.sale then
            local who = item.sale.who
            local held = 0
            for _, other in ipairs(session.items or {}) do
                if other.owner == who then
                    held = held + 1
                end
            end
            GameTooltip:AddLine(string.format(L.boardTipBuyer, ColoredName(session.members[who] or { name = who }, who),
                held, view.Money(info.paid[who] or 0)), 1, 0.82, 0)
        end
    end
    GameTooltip:AddLine(L.boardTipClicks, 0.5, 0.8, 1)
    GameTooltip:Show()
end

-- 템 목록을 채우고 보이는 줄 수를 돌려준다. 22줄이 넘으면 휠로 내리고 오른쪽에 스크롤 표시를 보인다.
function view.FillBoard(lines, session, info, me)
    local visible = math.min(#lines, view.BOARD_ROWS)
    scrollOffset = math.max(0, math.min(scrollOffset, #lines - visible))
    for index = 1, view.BOARD_ROWS do
        local line = index <= visible and lines[index + scrollOffset] or nil
        local row = view.boardRows[index]
        if line then
            row = row or view.NewBoardRow(index)
            view.boardRows[index] = row
            view.FillBoardRow(row, line, index + scrollOffset, session, info, me)
        elseif row then
            row.item = nil
            row:Hide()
        end
    end
    if #lines > view.BOARD_ROWS then
        local height = view.BOARD_ROWS * view.BOARD_ROW
        local thumbHeight = math.max(12, math.floor(height * view.BOARD_ROWS / #lines))
        view.track:SetHeight(height)
        view.thumb:SetHeight(thumbHeight)
        view.thumb:ClearAllPoints()
        view.thumb:SetPoint("TOP", view.track, "TOP", 0,
            -(height - thumbHeight) * scrollOffset / (#lines - view.BOARD_ROWS))
        view.track:Show()
        view.thumb:Show()
    else
        view.track:Hide()
        view.thumb:Hide()
    end
    return visible
end

function view.HideBoard()
    for _, row in pairs(view.boardRows) do
        row.item = nil
        row:Hide()
    end
end

-- 골팟 아래 한 줄: "받음 13,300골드 · 1인당 332골드"(셈은 Payout.lua의 정산과 같다). 금액은 골드까지만 쓴다
-- (실버까지는 정산 창에). 인원 수와 안 넘긴 템 수는 넣지 않는다: 인원은 정산 창에, 안 넘긴 템은 목록 맨 위
-- "아직 안 넘긴 템 N"에 있다(2026-11-23 전에는 넣었다가 게임에서 줄이 넘쳤다).
function view.GoldText(copper)
    if math.floor((copper or 0) / 10000) < 1 then
        return view.Money(copper)
    end
    return L.TR_GOLD:format(view.PaidMoney(copper))
end

function view.GoldFooter(session)
    local r = ns.PayoutSettlement and ns.PayoutSettlement(session)
    local got = r and r.got or 0
    if r and r.share then
        return string.format(L.footerGold, view.GoldText(got), view.GoldText(r.share))
    end
    return string.format(L.footerGoldNoShare, view.GoldText(got))
end

-- 위쪽 [주팟|골팟]: 보는 기록의 화면만 바꾼다(기록마다 기억, 새 기록은 주팟). 골팟으로 바꾸면 정산 창을 연다.
function view.SetMode(gold)
    local session = ViewedSession()
    if not session or session.upcoming then
        return
    end
    session.mode = gold and "gold" or nil
    if gold and ns.ShowPayout then
        ns.ShowPayout()
    end
    ReleaseOrder()
    scrollOffset = 0
    Refresh()
end

-- 위쪽 단추: 지금 화면 단추는 금색, 다른 쪽은 회색. 골팟이면 [선입] 자리에 [정산]. 기록이 없거나 다음 판 쪽은 숨긴다.
function view.UpdateHeader(session, gold)
    local show = session ~= nil and not session.upcoming
    header.modeLoot:SetShown(show)
    header.modeGold:SetShown(show)
    if gold then
        header.modeLoot.text:SetTextColor(0.55, 0.55, 0.55)
        header.modeGold.text:SetTextColor(1, 0.82, 0)
    else
        header.modeLoot.text:SetTextColor(1, 0.82, 0)
        header.modeGold.text:SetTextColor(0.55, 0.55, 0.55)
    end
    header.claims:SetShown(not gold)
    header.payout:SetShown(gold)
    -- [전리품]은 늘 보인다. [주팟|골팟]이 숨으면 빈자리 없이 [선입]([정산]과 같은 자리) 왼쪽에 붙는다.
    -- 모의 시험: tests/LootCount/test_loot_rolls_button.py (anchor_of)
    header.lootRolls:ClearAllPoints()
    header.lootRolls:SetPoint("RIGHT", show and header.modeLoot or header.claims, "LEFT", -6, 0)
end

local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    db.position = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    frame:SetUserPlaced(false)    -- 위치는 이 애드온이 저장한다
    if ns.DockLayout then
        ns.DockLayout()               -- 붙은 창을 새 자리에 맞춰 다시 쌓는다(Dock.lua)
    end
end

local function ShowRecord(index)
    if not testSession and index >= -1 and index <= #db.history and index ~= viewIndex then
        ReleaseOrder()
        viewIndex, scrollOffset = index, 0
        Refresh()
    end
end

-- 기록 목록의 한 줄: "가라앉은 도시  ·  11/17 00:21  ·  6득".
local function RecordLabel(session)
    return (session.mapName or L.beforeDungeon) .. "  ·  " .. date("%m/%d %H:%M", session.started or time())
        .. "  ·  " .. string.format(L.wonTotal, CountAll(session))
end

-- 미터기의 구간 고르기처럼 기록 목록을 띄운다: 다음 판, 이번 판, 이전 기록들. 고르면 그 기록으로 넘어간다.
local function OpenRecordMenu(owner)
    if testSession then
        Say(L.testNoPick)
        return
    end
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.pickRecordTitle)
        local function Radio(text, index)
            root:CreateRadio(text, function()
                return viewIndex == index
            end, function()
                ShowRecord(index)
                return MenuResponse and MenuResponse.Close
            end)
        end
        Radio("|cff66ccff" .. L.nextRunTitle .. "|r  ·  " .. string.format(L.reserveCount, #db.nextClaims), -1)
        Radio(L.thisRun .. "  ·  " .. (db.session and RecordLabel(db.session) or L.noRecord), 0)
        for index, session in ipairs(db.history) do
            Radio(string.format(L.earlierShort, index) .. "  ·  " .. RecordLabel(session), index)
        end
    end)
end

local function CreateWindow()
    frame = CreateFrame("Frame", "LootCountFrame", UIParent)
    frame:SetSize(WIDTH, view.ROWS_TOP + ROW_HEIGHT + view.FOOTER_LINE)
    local position = db.position or DEFAULT_POSITION
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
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
    frame:SetScript("OnMouseWheel", function(_, delta)
        Scroll(delta)
    end)
    frame:SetScript("OnShow", function()
        Refresh()
    end)
    frame:SetScript("OnHide", function()
        ReleaseOrder()
        if claimUI.box then
            claimUI.box:ClearFocus()
        end
        if testSession then
            claimWho = nil                -- 테스트의 가짜 사람을 고른 채로 남기지 않는다
        end
        testSession = nil                 -- 창을 닫으면 테스트가 끝난다
    end)
    frame:Hide()
    table.insert(UISpecialFrames, "LootCountFrame")   -- ESC로 닫기

    Decorate(frame)
    Divider(frame, -HEADER_HEIGHT + 3)
    -- 칸 이름 줄(기록 이름 줄 아래, 줄 목록 위)
    header.colReserve = NewText(frame, 10, 0.55, 0.55, 0.55)
    header.colReserve:SetPoint("BOTTOM", frame, "TOPLEFT", view.INSET + RESERVE_RIGHT - RESERVE_SIZE / 2, -HEADER_HEIGHT + 5)
    header.colReserve:SetText(L.colReserve)
    header.colItems = NewText(frame, 10, 0.55, 0.55, 0.55)
    header.colItems:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + ICON_X, -HEADER_HEIGHT + 5)
    header.colGreed = NewText(frame, 10, 0.55, 0.55, 0.55)
    header.colGreed:SetPoint("BOTTOMLEFT", frame, "TOPLEFT", view.INSET + GREED_X, -HEADER_HEIGHT + 5)
    header.colGreed:SetText(L.colGreed)
    -- 격자(11명부터)일 때 오른쪽 칸의 칸 이름. 왼쪽 칸은 위의 colReserve·colItems를 옮겨 쓴다(view.PlaceLabels).
    header.colReserve2 = NewText(frame, 10, 0.55, 0.55, 0.55)
    header.colReserve2:SetText(L.colReserve)
    header.colItems2 = NewText(frame, 10, 0.55, 0.55, 0.55)
    -- 번호·이름 머리글(2026-12-07, 격자는 두 칸 모두). 자리는 view.PlaceLabels가 정한다.
    for _, key in ipairs({ "colNumber", "colName", "colNumber2", "colName2" }) do
        header[key] = NewText(frame, 10, 0.55, 0.55, 0.55)
        header[key]:SetText(key:find("Number") and L.colNumber or L.colName)
    end
    -- 누르면 정렬(번호 = 파티 순서, 이름, 획득 = 득 수). 다시 누르면 거꾸로(view.ClickSort).
    view.SortButton(header.colNumber, "party")
    view.SortButton(header.colName, "name")
    view.SortButton(header.colItems, "count")
    view.SortButton(header.colNumber2, "party")
    view.SortButton(header.colName2, "name")
    view.SortButton(header.colItems2, "count")

    header.title = NewText(frame, 14, 1, 0.82, 0)
    header.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    header.title:SetText(TITLE)
    header.info = NewText(frame, 11, 0.7, 0.7, 0.7)
    header.info:SetPoint("TOPLEFT", frame, "TOPLEFT", 24, -27)
    header.info:SetWidth(WIDTH - 34)
    -- 기록 이름 줄: 누르면 미터기의 구간 고르기처럼 기록 목록이 뜬다. 끌면 창이 움직인다.
    header.pick = CreateFrame("Button", nil, frame)
    header.pick:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -24)
    header.pick:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -24)
    header.pick:SetHeight(18)
    header.pick:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    header.pick:RegisterForDrag("LeftButton")
    local pickArrow = header.pick:CreateTexture(nil, "ARTWORK")
    pickArrow:SetSize(13, 9)
    pickArrow:SetPoint("LEFT", header.pick, "LEFT", 3, 0)
    pickArrow:SetAtlas("UI-HUD-ActionBar-PageDownArrow-Up")    -- 엘스미어가 포에버에서 쓰는 아틀라스
    local pickHighlight = header.pick:CreateTexture(nil, "HIGHLIGHT")
    pickHighlight:SetAllPoints()
    pickHighlight:SetColorTexture(1, 1, 1, 0.08)
    header.pick:SetScript("OnClick", function(self)
        OpenRecordMenu(self)
    end)
    header.pick:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    header.pick:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    header.pick:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText(L.tipPickRecord[1], 1, 1, 1)
        for index = 2, #L.tipPickRecord do
            GameTooltip:AddLine(L.tipPickRecord[index], 0.8, 0.8, 0.8)
        end
        GameTooltip:AddLine(string.format(L.keepsUpTo, HISTORY_SIZE), 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    header.pick:SetScript("OnLeave", HideTooltip)

    header.close = NewButton(frame, "X", 20, function()
        frame:Hide()
    end, L.tipClose)
    header.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)
    -- 위쪽 단추(2026-11-23 개편): 선입 · 공지 · … · X. 초기화·삭제와 다른 창 열기는 … 메뉴에 있다.
    -- "…"(U+2026)는 2002.ttf와 FRIZQT__에 모두 있다("⋯"는 없다).
    header.more = NewButton(frame, "…", 20, function(self)
        view.OpenMore(self)
    end, L.tipMore)
    header.more:SetPoint("RIGHT", header.close, "LEFT", -4, 0)
    header.share = NewButton(frame, L.btnShare, 36, function(self)
        OpenShareMenu(self)
    end, L.tipShare)
    header.share:SetPoint("RIGHT", header.more, "LEFT", -4, 0)
    header.claims = NewButton(frame, L.reserves, 36, function()
        ToggleClaims()
    end, L.tipReserves)
    header.claims:SetPoint("RIGHT", header.share, "LEFT", -4, 0)
    -- 골팟 화면에서는 [선입] 자리에 [정산](같은 자리에 하나만 보인다, view.UpdateHeader).
    header.payout = NewButton(frame, L.btnPayout, 36, function()
        if ns.TogglePayout then
            ns.TogglePayout()             -- Payout.lua의 정산 창
        end
    end, L.tipPayout)
    header.payout:SetPoint("RIGHT", header.share, "LEFT", -4, 0)
    header.payout:Hide()
    -- [주팟|골팟]: 보는 기록의 화면 바꾸기(룰은 그대로, 2026-11-23 개편 3단계)
    header.modeGold = NewButton(frame, L.btnModeGold, 32, function()
        view.SetMode(true)
    end, L.tipModeGold)
    header.modeGold:SetPoint("RIGHT", header.claims, "LEFT", -6, 0)
    header.modeLoot = NewButton(frame, L.btnModeLoot, 32, function()
        view.SetMode(false)
    end, L.tipModeLoot)
    header.modeLoot:SetPoint("RIGHT", header.modeGold, "LEFT", -1, 0)
    -- [전리품](2026-12-08 "득 장부에서 보는 버튼 ... 마지막 전리품"): 전리품 주사위 창(GameRolls.lua, 가장 최근
    -- 묶음)을 열고 닫는다. 자리는 view.UpdateHeader가 정한다([주팟|골팟]이 숨으면 [선입] 왼쪽).
    header.lootRolls = NewButton(frame, L.btnLootRolls, 40, function()
        if ns.ToggleLootRolls then
            ns.ToggleLootRolls()
        end
    end, L.tipLootRolls)
    header.lootRolls:SetPoint("RIGHT", header.modeLoot, "LEFT", -6, 0)

    for index = 1, MAX_ROWS do
        rows[index] = NewRow(index)
    end

    -- 한글은 글자 사이에서도 자동 줄바꿈이 될 수 있어서, 여러 줄 글은 모두 직접 나눈다.
    -- 자동 줄바꿈은 켜 두되 각 줄이 너비 안에 들어오게 해서, 재는 값이 어긋날 때만 안전망으로 쓴다.
    footer.empty = NewText(frame, 12, 0.8, 0.8, 0.8)
    footer.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -HEADER_HEIGHT - FOOTER_GAP)
    footer.empty:SetWidth(WIDTH - 24)
    footer.empty:SetWordWrap(true)
    footer.empty:SetSpacing(2)
    footer.empty:SetText(L.emptyRecord)
    -- 오른쪽 아래 [결과 공지]: 누가 몇 득인지 올린다(공지 메뉴의 "득 수와 무득자"와 같다).
    -- 그 왼쪽 한 줄은 요약("득 36개 · 무득 4명")이다. 2026-11-23 개편 전에는 무득자 이름 줄과
    -- 도움말 줄이 있었다(무득자는 이제 노란 칸, 도움말은 아이콘·줄 툴팁에 있다).
    footer.announce = NewButton(frame, L.btnAnnounce, 64, ShareSummary, L.tipAnnounceCounts)
    footer.announce:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -view.INSET, 8)
    -- 골팟 화면: 같은 자리에 [정산 공지](Payout.lua의 정산 공지와 같다. 글은 그 파일의 것을 쓴다).
    footer.goldAnnounce = NewButton(frame, L.PO_ANNOUNCE or L.btnAnnounce, 64, function()
        if ns.AnnouncePayout then
            ns.AnnouncePayout()
        end
    end, L.PO_ANNOUNCE_TIP)
    footer.goldAnnounce:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -view.INSET, 8)
    footer.goldAnnounce:Hide()
    footer.summary = NewText(frame, 12, 0.85, 0.85, 0.85)
    footer.summary:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", view.INSET + 2, 11)
    footer.summary:SetWidth(WIDTH - 2 * view.INSET - 72)   -- [결과 공지](64) 앞까지
    -- 아래 줄 위의 가는 구분선(2026-11-23 여백 개편)
    footer.rule = frame:CreateTexture(nil, "BORDER")
    footer.rule:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", view.INSET, view.FOOTER_LINE - 2)
    footer.rule:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -view.INSET, view.FOOTER_LINE - 2)
    footer.rule:SetHeight(1)
    footer.rule:SetColorTexture(0.2, 0.2, 0.22, 1)
    -- 격자가 20줄을 넘으면(40명 넘게) 오른쪽에 얇은 스크롤 표시. 내리기는 휠로 한다.
    view.track = frame:CreateTexture(nil, "ARTWORK")
    view.track:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -4, -view.ROWS_TOP)
    view.track:SetSize(4, view.GRID_ROWS * view.GRID_ROW)
    view.track:SetColorTexture(1, 1, 1, 0.08)
    view.track:Hide()
    view.thumb = frame:CreateTexture(nil, "OVERLAY")
    view.thumb:SetWidth(4)
    view.thumb:SetColorTexture(1, 0.82, 0, 0.6)
    view.thumb:Hide()
    -- 격자 두 칸 사이의 가는 세로선(격자일 때만, 높이는 view.FillGrid가 맞춘다)
    view.columnRule = frame:CreateTexture(nil, "BORDER")
    view.columnRule:SetWidth(1)
    view.columnRule:SetColorTexture(1, 1, 1, 0.08)
    view.columnRule:SetPoint("TOP", frame, "TOPLEFT", view.INSET + view.CELL_W + view.GRID_GAP / 2, -view.ROWS_TOP)
    view.columnRule:Hide()
end

local function TextHeight(text)
    local height = text:GetStringHeight()
    if not height or height < 1 then
        local _, lineBreaks = (text:GetText() or ""):gsub("\n", "")
        height = 14 * (lineBreaks + 1)
    end
    return height
end

Refresh = function()
    if not (frame and frame:IsShown()) then
        return
    end
    RefreshClaims()
    local session = ViewedSession()
    if not session then
        lastList = nil
        for _, row in ipairs(rows) do
            row.entry = nil
            row:Hide()
        end
        view.HideCells()
        view.HideBoard()
        view.goldSession, view.goldInfo = nil, nil
        view.UpdateHeader(nil, false)
        footer.goldAnnounce:Hide()
        header.info:SetText(L.noRecord)
        header.colReserve:Hide()
        header.colItems:Hide()
        header.colGreed:Hide()
        header.colReserve2:Hide()
        header.colItems2:Hide()
        view.PlaceNameLabels(header.colNumber, header.colName, nil)
        view.PlaceNameLabels(header.colNumber2, header.colName2, nil)
        view.PaintSortLabels(true)        -- 머리글 정렬 단추도 숨긴다
        footer.empty:Show()
        footer.announce:Hide()            -- 기록이 없으면 올릴 것도 없다
        footer.summary:SetText(L.hintEmpty)
        frame:SetHeight(HEADER_HEIGHT + FOOTER_GAP + TextHeight(footer.empty) + view.FOOTER_LINE)
        return
    end
    footer.empty:Hide()
    footer.announce:Show()
    local info
    if session.upcoming then
        info = "|cff66ccff" .. L.nextRunTitle .. "|r  ·  " .. string.format(L.reserveCount, #session.claims)
    elseif session.mode == "gold" then
        -- 골팟 화면: 득 수와 선입 수는 주팟에서만 쓴다(템 수는 목록의 묶음 제목에 있다)
        info = (session.mapName or L.beforeDungeon) .. "  ·  " .. date("%m/%d %H:%M", session.started)
    else
        info = (session.mapName or L.beforeDungeon) .. "  ·  " .. date("%m/%d %H:%M", session.started)
            .. "  ·  " .. string.format(L.wonTotal, CountAll(session))
        if session.claims and #session.claims > 0 then
            info = info .. "  ·  " .. string.format(L.reserveCount, #session.claims)
        end
    end
    if session.test then
        info = "|cffff8000" .. L.testTag .. "|r  ·  " .. info
    elseif not session.upcoming and viewIndex > 0 then
        info = "|cffffd100" .. string.format(L.earlierRecordN, viewIndex, #db.history) .. "|r  ·  " .. info
    end
    header.info:SetText(info)

    -- 10명까지는 줄(게임 주사위 기록이 있으면 입찰·차비 두 칸), 11명부터는 두 칸 격자(2026-11-23 개편).
    -- 골팟 화면이면 템 기준 목록(3단계: 안 넘긴 템 → 판 템 최근 것부터 → 그 밖의 템).
    local gold = session.mode == "gold" and not session.upcoming
    view.UpdateHeader(session, gold)
    local split = session.rolls ~= nil and #session.rolls > 0
    local list = BuildRows(session)
    lastList = list
    local grid = not gold and #list >= view.GRID_FROM
    view.PlaceLabels(grid, split, gold)
    local shown, rowHeight
    if gold then
        for _, row in ipairs(rows) do
            row.entry = nil
            row:Hide()
        end
        view.HideCells()
        local info, me = view.GoldInfo(session), view.Me()
        view.goldSession, view.goldInfo = session, info
        local lines = view.BoardLines(session, me)
        shown = view.FillBoard(lines, session, info, me)
        rowHeight = view.BOARD_ROW
    elseif grid then
        view.HideBoard()
        view.goldSession, view.goldInfo = nil, nil
        for _, row in ipairs(rows) do
            row.entry = nil
            row:Hide()
        end
        shown = view.FillGrid(list, session, split)
        rowHeight = view.GRID_ROW
    else
        view.HideBoard()
        view.HideCells()
        view.goldSession, view.goldInfo = nil, nil
        shown = math.min(#list, MAX_ROWS)
        scrollOffset = math.max(0, math.min(scrollOffset, #list - shown))
        for index, row in ipairs(rows) do
            local entry = list[index + scrollOffset]
            if index <= shown and entry then
                FillRow(row, entry, index, session, split)
                row:Show()
            else
                row.entry = nil
                row:Hide()
            end
        end
        rowHeight = ROW_HEIGHT
    end

    -- 아래 한 줄: 득 수와 무득 수(다음 판에서는 선입 수와 아직 안 적은 사람 수). 그 사람들 칸은 노랗다.
    local flagged = 0
    for _, entry in ipairs(list) do
        if view.Flagged(entry, session) then
            flagged = flagged + 1
        end
    end
    footer.announce:SetShown(not gold)
    footer.goldAnnounce:SetShown(gold)
    local summary
    if #list == 0 then
        summary = "|cff8f8f8f" .. L.noMembers .. "|r"
    elseif gold then
        summary = view.GoldFooter(session)
    elseif session.upcoming then
        summary = flagged > 0 and string.format(L.footerNextRun, #session.claims, flagged)
            or string.format(L.footerNextRunAll, #session.claims)
    else
        local won = CountAll(session)
        summary = flagged > 0 and string.format(L.footerSummary, won, flagged)
            or string.format(L.footerSummaryNone, won)
    end
    footer.summary:SetText(summary)
    frame:SetHeight(view.ROWS_TOP + shown * rowHeight + view.FOOTER_LINE)
end

function LootCount_Toggle()
    if not db then
        return
    end
    if not frame then
        CreateWindow()
    end
    if frame:IsShown() then
        frame:Hide()
    else
        -- 다음 판 선입이 있으면 그 쪽부터 보여 준다(< 로 지난 기록).
        viewIndex, scrollOffset = HasNextRun() and -1 or 0, 0
        frame:Show()
    end
end

-------------------------------------------------------------------------------
-- 선입 칸: 창 오른쪽에 붙는다. 사람을 고르고, 템 링크(Shift+클릭)나 메모를 적어 둔다.
-------------------------------------------------------------------------------
local CLAIM_WIDTH = 270
local CLAIM_LIST_TOP = 158
local CLAIM_ROW_HEIGHT = 20
local CLAIM_MAX_ROWS = 12
local CLAIM_FOOTER = 44

-- 새 선입을 적을 곳과 그 설명. 테스트 중이면 테스트 기록, 그 밖에는 본 창이 보여 주는 기록(지금 기록,
-- 이전 기록. 모집 중의 던전 전 판도 지금 기록이다). "다음 판" 쪽이거나 기록이 없으면 다음 판 목록에 두었다가
-- 새 판이 시작되거나 던전에 들어가면 붙인다.
local function ClaimTarget()
    if testSession then
        return ClaimsOf(testSession), "|cffff8000" .. L.testTag .. "|r", testSession
    end
    -- 본 창이 보여 주는 쪽을 따른다: 다음 판(-1), 지금 기록(0), 이전 기록(1 이상).
    local session
    if viewIndex == 0 then
        session = db.session
    elseif viewIndex > 0 then
        session = db.history[viewIndex]
    end
    if not session then
        return db.nextClaims, L.nextRun, nil
    end
    local label = viewIndex == 0 and L.thisRun or string.format(L.earlierRecordN, viewIndex, #db.history)
    return ClaimsOf(session), label .. "  ·  " .. (session.mapName or L.beforeDungeon), session
end

-- 고를 수 있는 사람: 대상 기록의 사람들과 지금 그룹(테스트면 테스트 사람들만). 이름 순.
local function ClaimCandidates(session)
    local list, seen = {}, {}
    local function Add(key, name, class)
        if key and not seen[key] then
            seen[key] = true
            table.insert(list, { key = key, name = name or key, class = class })
        end
    end
    if session then
        for key, member in pairs(session.members) do
            Add(key, member.name, member.class)
        end
    end
    if not (session and session.test) then
        for _, unit in ipairs(GroupUnits()) do
            if UnitExists(unit) then
                local name = UnitName(unit)
                local _, class = UnitClass(unit)
                Add(KeyOf(name), Short(name), Plain(class))
            end
        end
    end
    table.sort(list, function(a, b)
        return a.name < b.name
    end)
    return list
end

local function PickWho(button)
    if not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    local _, _, session = ClaimTarget()
    local people = ClaimCandidates(session)
    MenuUtil.CreateContextMenu(button, function(_, root)
        root:CreateTitle(L.pickWhoTitle)
        for _, person in ipairs(people) do
            root:CreateButton(ColoredName(person, person.key), function()
                claimWho = person
                RefreshClaims()
            end)
        end
    end)
end

-- 입력란의 글을 고른 사람의 선입으로 적는다. 템 링크가 있으면 링크로, 나머지 글은 메모로.
local function AddClaimFromBox()
    local box = claimUI.box
    local text = strtrim(box:GetText() or "")
    local editing = claimUI.editing
    claimUI.editing = nil
    if text == "" then
        box:ClearFocus()
        RefreshClaims()
        return
    end
    if not claimWho then
        claimUI.editing = editing
        Say(L.pickWhoFirst)
        return
    end
    local claims, _, session = ClaimTarget()
    local link = ItemLink(text)
    -- 이미 선입된 템은 다시 선입할 수 없다(파티 룰: 파티에 들어올 때 먼저 말한 사람). 고치는 중인 그 선입은
    -- 빼고 본다. 막히면 고치던 선입은 그대로 남는다.
    local linkID = link and tonumber(link:match("item:(%d+)"))
    if linkID then
        for _, other in ipairs(claims) do
            if other ~= editing and other.id == linkID then
                claimUI.editing = editing
                Say(string.format(L.alreadyReserved, other.link or link, other.name or "?"))
                return
            end
        end
    end
    if editing then
        RemoveClaim(session, claims, editing)   -- 고치기는 예전 것을 지우고 새로 적는 것(선입 표시도 다시 맞춘다)
    end
    local note = text
    if link then
        note = strtrim((text:gsub("|c[^|]*|Hitem:.-|r", ""):gsub("|Hitem:.-|h.-|h", "")))
    end
    local claim = {
        owner = claimWho.key, name = claimWho.name, class = claimWho.class,
        link = link, id = link and tonumber(link:match("item:(%d+)")) or nil,
        note = note ~= "" and note or nil, at = time(),
    }
    table.insert(claims, claim)
    -- 선입은 1인 1개가 기본 룰이다. 특수한 경우가 있어 막지는 않고 알려만 준다.
    local mine = 0
    for _, other in ipairs(claims) do
        if other.owner == claim.owner then
            mine = mine + 1
        end
    end
    if mine > 1 then
        Say(string.format(L.moreThanOneReserve, claim.name or claim.owner, mine))
    end
    -- 선입을 늦게 적어 그 사람이 이미 얻은 템이면 바로 선입 표시한다.
    if session and claim.id then
        for _, item in ipairs(session.items) do
            if item.id == claim.id and item.owner == claim.owner and not item.claimed then
                item.excluded, item.claimed, claim.done = true, true, true
                break
            end
        end
    end
    box:SetText("")
    box:ClearFocus()
    -- 다음 판에 적은 선입은 본 창의 "다음 판" 쪽에 보이므로 그 쪽으로 넘긴다.
    if not session and not testSession and frame and frame:IsShown() then
        viewIndex, scrollOffset = -1, 0
        ReleaseOrder()
    end
    Refresh()
end

-- 선입을 파티·공격대 채팅에 올린다. 한 사람에 한 줄: "[선입] Arden [템] 메모". 사람 순서는 처음 적은
-- 순서다. 한 사람이 여럿을 적었으면 그 사람 줄에 " · "로 잇고, 한 줄 한도를 넘으면 이름을 다시 붙여
-- 다음 줄로 나눈다. 2026-11-23 전에는 여러 사람을 한 줄에 이어 붙였다.
local function ShareClaims()
    if InCombatLockdown() then
        Say(L.shareInCombat)
        return
    end
    local claims, _, session = ClaimTarget()
    if #claims == 0 then
        Say(L.shareNoReserves)
        return
    end
    -- 2026-12-07 "먹은거 (받음) 말고 (O) (X) 로": 득이 하나라도 기록된 판이면 받은 선입은 (O), 아직이면 (X).
    -- 던전 전 판, 다음 판, 아직 아무것도 안 나온 판은 모두 (X)라서 붙이지 않는다. 메모로만 적은 선입(템 아이디
    -- 없음)은 받았는지 알 수 없어서 붙이지 않는다(코드 검토 뒤). 모의 시험: test_reserve_text.py
    local marks = session ~= nil and #(session.items or {}) > 0
    local byOwner, order = {}, {}
    for _, claim in ipairs(claims) do
        local who = claim.owner or claim.name or "?"
        if not byOwner[who] then
            byOwner[who] = {}
            table.insert(order, who)
        end
        local what = claim.link or "?"
        if claim.link and claim.note then
            what = what .. " " .. claim.note
        elseif claim.note then
            -- 메모로만 적은 선입도 템 이름처럼 [ ]로 감싼다("[막넴 지팡이]"). 이미 감싸 적었으면 그대로.
            what = claim.note:find("^%[.*%]$") and claim.note or ("[" .. claim.note .. "]")
        end
        if marks and claim.id then
            what = what .. " " .. (claim.done and L.shareGot or L.shareNotGot)
        end
        table.insert(byOwner[who], what)
    end
    local lines = {}
    for _, who in ipairs(order) do
        PackLines(L.shareReservesHead .. who .. " ", byOwner[who], " · ", lines)
    end
    SendLines(lines, session and session.test)
end

local function ClaimRowEnter(self)
    local claim = self.claim
    if claim then
        ClaimTooltip(self, claim, claim.link and L.tipReserveRowLink or L.tipReserveRow)
    end
end

local function NewClaimRow(index)
    local panel = claimUI.panel
    local row = CreateFrame("Button", nil, panel)
    row:SetSize(CLAIM_WIDTH - 16, CLAIM_ROW_HEIGHT)
    row:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -CLAIM_LIST_TOP - (index - 1) * CLAIM_ROW_HEIGHT)
    row.edit = row:CreateTexture(nil, "BACKGROUND")      -- 고치는 중인 선입 표시
    row.edit:SetAllPoints()
    row.edit:SetColorTexture(1, 0.82, 0, 0.15)
    row.edit:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(16, 16)
    row.icon:SetPoint("LEFT", row, "LEFT", 2, 0)
    row.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.name = NewText(row, 12)
    row.name:SetPoint("LEFT", row, "LEFT", 22, 0)
    row.name:SetWidth(64)
    row.text = NewText(row, 12)
    row.text:SetPoint("LEFT", row, "LEFT", 90, 0)
    row.text:SetWidth(110)
    row.state = NewText(row, 11, 0.3, 1, 0.3)
    row.state:SetPoint("LEFT", row, "LEFT", 204, 0)
    row.remove = NewButton(row, "X", 16, function(self)
        local claim = self:GetParent().claim
        if claim then
            local claims, _, session = ClaimTarget()
            RemoveClaim(session, claims, claim)
            if claimUI.editing == claim then
                claimUI.editing = nil
                claimUI.box:SetText("")
            end
            HideTooltip()
            Refresh()
        end
    end)
    row.remove:SetPoint("RIGHT", row, "RIGHT", -2, 0)
    row:SetScript("OnEnter", ClaimRowEnter)
    row:SetScript("OnLeave", HideTooltip)
    row:SetScript("OnClick", function(self)
        local claim = self.claim
        if not claim then
            return
        end
        if claim.link and IsModifiedClick("CHATLINK") then
            InsertLink(claim.link)
            return
        end
        EditClaim(claim)                  -- 고치기: 그 선입을 사람 칸과 입력란에 불러온다
    end)
    return row
end

-- 여러 줄 안내 글. 줄은 직접 나누고, 자동 줄바꿈은 안전망으로만 켜 둔다.
local function NoteText(parent, text)
    local note = NewText(parent, 10, 0.55, 0.55, 0.55)
    note:SetWidth(CLAIM_WIDTH - 20)
    note:SetWordWrap(true)
    note:SetSpacing(3)
    note:SetText(text)
    return note
end

local function CreateClaimPanel()
    local panel = CreateFrame("Frame", nil, frame)
    claimUI.panel = panel
    panel:SetWidth(CLAIM_WIDTH)
    panel:SetHeight(CLAIM_LIST_TOP + CLAIM_ROW_HEIGHT + CLAIM_FOOTER)
    panel:SetPoint("TOPLEFT", frame, "TOPRIGHT", 4, 0)
    panel:SetClampedToScreen(true)
    panel:EnableMouse(true)
    panel:Hide()
    panel:SetScript("OnShow", function()
        RefreshClaims()
    end)
    Decorate(panel)
    Divider(panel, -45)
    Divider(panel, -CLAIM_LIST_TOP + 6)

    local title = NewText(panel, 14, 1, 0.82, 0)
    title:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -8)
    title:SetText(L.reserves)
    claimUI.target = NewText(panel, 11, 0.7, 0.7, 0.7)
    claimUI.target:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -27)
    claimUI.target:SetWidth(CLAIM_WIDTH - 20)
    local close = NewButton(panel, "X", 20, function()
        panel:Hide()
    end, { L.closeReserves })
    close:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -8, -6)

    local whoLabel = NewText(panel, 12, 0.8, 0.8, 0.8)
    whoLabel:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -56)
    whoLabel:SetText(L.whoText)
    claimUI.who = NewButton(panel, "", 150, function(self)
        PickWho(self)
    end, L.tipWho)
    claimUI.who:SetPoint("LEFT", whoLabel, "RIGHT", 10, 0)

    local box = CreateFrame("EditBox", nil, panel)
    claimUI.box = box
    box:SetSize(CLAIM_WIDTH - 74, 20)
    box:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -80)
    box:SetFont(FONT, 12, "")
    box:SetTextInsets(6, 6, 0, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(255)
    local boxBackground = box:CreateTexture(nil, "BACKGROUND")
    boxBackground:SetAllPoints()
    boxBackground:SetColorTexture(1, 1, 1, 0.08)
    local placeholder = NewText(box, 11, 0.5, 0.5, 0.5)
    placeholder:SetPoint("LEFT", box, "LEFT", 6, 0)
    placeholder:SetText(L.boxPlaceholder)
    local function UpdatePlaceholder()
        placeholder:SetShown(box:GetText() == "" and not box:HasFocus())
    end
    box:SetScript("OnEditFocusGained", UpdatePlaceholder)
    box:SetScript("OnEditFocusLost", UpdatePlaceholder)
    box:SetScript("OnTextChanged", UpdatePlaceholder)
    box:SetScript("OnEnterPressed", AddClaimFromBox)
    box:SetScript("OnEscapePressed", function(self)
        if claimUI.editing then
            claimUI.editing = nil         -- 고치기 그만두기
            self:SetText("")
            RefreshClaims()
        end
        self:ClearFocus()
    end)
    local add = NewButton(panel, L.btnAdd, 44, AddClaimFromBox, L.tipAdd)
    add:SetPoint("LEFT", box, "RIGHT", 6, 0)
    claimUI.add = add

    local help = NoteText(panel, L.reserveHelp)
    help:SetPoint("TOPLEFT", panel, "TOPLEFT", 10, -108)

    claimUI.rows = {}
    for index = 1, CLAIM_MAX_ROWS do
        claimUI.rows[index] = NewClaimRow(index)
    end
    claimUI.empty = NewText(panel, 12, 0.6, 0.6, 0.6)
    claimUI.empty:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -CLAIM_LIST_TOP - 3)
    claimUI.empty:SetText(L.noReserves)
    claimUI.more = NewText(panel, 11, 0.6, 0.6, 0.6)
    -- 오른쪽 아래 [선입 공지]: 본 창의 [결과 공지]처럼 아래에 둔다(2026-11-23 전에는 위쪽 X 옆에 "공유"로
    -- 있었다). 안내 글은 그 왼쪽까지만 쓴다(가장 긴 줄이 158px쯤이라 182px에 들어간다).
    local share = NewButton(panel, L.btnAnnounceReserves, 64, ShareClaims, L.tipShareReserves)
    share:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -8, 8)
    local footer = NoteText(panel, L.reserveFooter)
    footer:SetWidth(CLAIM_WIDTH - 88)
    footer:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 10, 8)
    if ns.DockRegister then
        ns.DockRegister("claims", panel, 4, nil, true, L.reserves)   -- 붙는 창 순서 4번째(떼지 않는다)
    end
end

RefreshClaims = function()
    local panel = claimUI.panel
    if not (panel and panel:IsVisible()) then
        return
    end
    local claims, label = ClaimTarget()
    -- 고치던 선입이 이 목록에 없으면(다른 기록으로 넘겼거나 지웠으면) 고치기를 그만둔다.
    if claimUI.editing then
        local found = false
        for _, claim in ipairs(claims) do
            if claim == claimUI.editing then
                found = true
                break
            end
        end
        if not found then
            claimUI.editing = nil
        end
    end
    claimUI.add.text:SetText(claimUI.editing and L.btnSave or L.btnAdd)
    claimUI.target:SetText(label)
    claimUI.who.text:SetText(claimWho and ColoredName(claimWho, claimWho.key) or ("|cff8f8f8f" .. L.clickToChoose .. "|r"))
    local sorted = {}
    for _, claim in ipairs(claims) do
        table.insert(sorted, claim)
    end
    table.sort(sorted, function(a, b)
        if a.name ~= b.name then
            return (a.name or "") < (b.name or "")
        end
        return (a.at or 0) < (b.at or 0)
    end)
    local visible = math.min(#sorted, CLAIM_MAX_ROWS)
    for index, row in ipairs(claimUI.rows) do
        local claim = index <= visible and sorted[index] or nil
        row.claim = claim
        row.edit:SetShown(claim ~= nil and claim == claimUI.editing)
        if claim then
            row.icon:SetTexture(ClaimIcon(claim))
            row.name:SetText(ColoredName(claim, claim.owner))
            row.text:SetText(claim.link or ("|cffd0d0d0" .. (claim.note or "") .. "|r"))
            row.state:SetText(claim.done and L.gotIt or "")
            row:Show()
        else
            row:Hide()
        end
    end
    claimUI.empty:SetShown(#sorted == 0)
    local rowsHeight = math.max(visible, 1) * CLAIM_ROW_HEIGHT
    local extra = #sorted - visible
    claimUI.more:ClearAllPoints()
    claimUI.more:SetPoint("TOPLEFT", panel, "TOPLEFT", 12, -CLAIM_LIST_TOP - rowsHeight - 2)
    claimUI.more:SetText(extra > 0 and string.format(L.moreN, extra) or "")
    panel:SetHeight(CLAIM_LIST_TOP + rowsHeight + (extra > 0 and 16 or 0) + CLAIM_FOOTER)
end

-- who를 주면 그 사람을 골라 둔 채로 열고 입력란에 커서를 둔다. 없으면 열기·닫기.
-- 창이 닫혀 있었으면 칸이 안 보였던 것이므로 연다.
ToggleClaims = function(who)
    local wasVisible = claimUI.panel ~= nil and claimUI.panel:IsVisible()
    if not (frame and frame:IsShown()) then
        LootCount_Toggle()
    end
    if not claimUI.panel then
        CreateClaimPanel()
    end
    if who then
        claimWho = who
        claimUI.panel:Show()
        claimUI.box:SetFocus()
    else
        claimUI.panel:SetShown(not wasVisible)
    end
    RefreshClaims()
end

-- 입력란에 커서가 있을 때 Shift+클릭한 템 링크를 넣는다. 게임은 채팅 입력란이 열려 있을 때만
-- 링크를 넣으므로, 그 함수 뒤에 붙어서 이 입력란에 넣어 준다.
local lastInsert, lastInsertTime
local function OnInsertLink(link)
    local box = claimUI.box
    if not (box and box:HasFocus() and type(link) == "string") then
        return
    end
    local now = GetTime()
    if link == lastInsert and now == lastInsertTime then
        return      -- 한 번의 클릭으로 두 함수가 함께 불린 경우
    end
    lastInsert, lastInsertTime = link, now
    box:Insert(link)
end
if ChatFrameUtil and ChatFrameUtil.InsertLink then
    hooksecurefunc(ChatFrameUtil, "InsertLink", OnInsertLink)
end
if ChatEdit_InsertLink then
    hooksecurefunc("ChatEdit_InsertLink", OnInsertLink)
end

-------------------------------------------------------------------------------
-- 테스트: /득 테스트 (5인), /득 테스트 공격대 (20인)
-- 내 장비·가방에 있는 템 링크와 게임의 전리품 문구(LOOT_ITEM 등)로 가짜 전리품 줄을 만들어,
-- 실제 던전과 같은 길(ParseLoot, AddLoot)로 읽고 센다. 기록은 저장하지 않고 창을 닫으면 사라진다.
-------------------------------------------------------------------------------
local TEST_PARTY_SIZE = 4
-- lootName: 전리품 줄에 쓰는 이름. 포에버의 "이름 성"과 서버가 붙은 이름을 흉내 낸다.
local TEST_MEMBERS = {
    { name = L.testNames[1], class = "WARRIOR", lootName = L.testLootNames[1] },
    { name = L.testNames[2], class = "MAGE", lootName = L.testLootNames[2] },
    { name = L.testNames[3], class = "PRIEST" },
    { name = L.testNames[4], class = "ROGUE" },
    { name = L.testNames[5], class = "DRUID" },
    { name = L.testNames[6], class = "HUNTER" },
    { name = L.testNames[7], class = "WARLOCK" },
    { name = L.testNames[8], class = "PALADIN" },
    { name = L.testNames[9], class = "SHAMAN" },
    { name = L.testNames[10], class = "PRIEST" },
    { name = L.testNames[11], class = "MAGE" },
    { name = L.testNames[12], class = "WARLOCK" },
    { name = L.testNames[13], class = "WARRIOR" },
    { name = L.testNames[14], class = "ROGUE" },
    { name = L.testNames[15], class = "DRUID" },
    { name = L.testNames[16], class = "WARRIOR", absent = true },   -- 그룹을 나간 사람
    { name = L.testNames[17], class = "SHAMAN" },
    { name = L.testNames[18], class = "PALADIN" },
    { name = L.testNames[19], class = "HUNTER" },
    -- 40명 공격대 테스트(2026-11-23 개편: 격자를 보려고 20명에서 늘렸다)
    { name = L.testNames[20], class = "MAGE" },
    { name = L.testNames[21], class = "PRIEST" },
    { name = L.testNames[22], class = "WARRIOR" },
    { name = L.testNames[23], class = "ROGUE" },
    { name = L.testNames[24], class = "DRUID" },
    { name = L.testNames[25], class = "HUNTER" },
    { name = L.testNames[26], class = "WARLOCK" },
    { name = L.testNames[27], class = "PALADIN" },
    { name = L.testNames[28], class = "SHAMAN" },
    { name = L.testNames[29], class = "MAGE" },
    { name = L.testNames[30], class = "PRIEST" },
    { name = L.testNames[31], class = "WARRIOR" },
    { name = L.testNames[32], class = "ROGUE" },
    { name = L.testNames[33], class = "DRUID" },
    { name = L.testNames[34], class = "HUNTER" },
    { name = L.testNames[35], class = "WARLOCK" },
    { name = L.testNames[36], class = "PALADIN" },
    { name = L.testNames[37], class = "SHAMAN" },
    { name = L.testNames[38], class = "MAGE" },
    { name = L.testNames[39], class = "PRIEST" },
}

local function OwnItemLinks()
    local links = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link then
            table.insert(links, link)
        end
    end
    if C_Container and C_Container.GetContainerNumSlots then
        for bag = 0, NUM_BAG_SLOTS or 4 do
            for slot = 1, C_Container.GetContainerNumSlots(bag) or 0 do
                local link = C_Container.GetContainerItemLink(bag, slot)
                if link then
                    table.insert(links, link)
                end
            end
        end
    end
    return links
end

-- 내 템을 획귀(bop)와 착귀(boe)로 나눈다(고급 이상, 퀘스트 템 제외). all은 줄 읽기만 시험할 때 쓴다.
local function SortOwnItems()
    local bop, boe, all, seen = {}, {}, {}, {}
    for _, link in ipairs(OwnItemLinks()) do
        local id = tonumber(link:match("item:(%d+)"))
        if id and not seen[id] then
            seen[id] = true
            table.insert(all, link)
            local _, _, quality, _, _, _, _, _, _, _, _, classID, _, bindType = GetItemInfo(link)
            if quality and quality >= MIN_QUALITY and classID ~= CLASS_QUEST then
                if bindType == BIND_ON_PICKUP then
                    table.insert(bop, link)
                elseif bindType == BIND_ON_EQUIP then
                    table.insert(boe, link)
                end
            end
        end
    end
    return bop, boe, all
end

-- 테스트에 쓸 템을 번호로 고른다: 획귀가 있으면 획귀, 없으면 착귀, 그것도 없으면 아무 템.
local function TestPool(bop, boe, all)
    local pool = (#bop > 0 and bop) or (#boe > 0 and boe) or all
    return function(index)
        return pool[(index - 1) % math.max(#pool, 1) + 1]
    end
end

-- 게임의 전리품 문구로 줄을 만든다. 문구가 없는 클라이언트면 그 줄은 건너뛰고, 문구는 있는데 줄을
-- 만들지 못하면(인자 수가 다르면) 그 문구 이름을 broken에 남긴다. 실패해도 테스트는 끝까지 간다.
local function TestLines(Pick, boe, raid)
    local lines, broken, me = {}, {}, UnitName("player")
    local function Add(key, name, link, count)
        local format = _G[key]
        if type(format) ~= "string" or not link then
            return
        end
        local text
        if name and count then
            text = FormatLine(format, name, link, count)
        elseif name then
            text = FormatLine(format, name, link)
        else
            text = FormatLine(format, link)
        end
        if text then
            table.insert(lines, { text = text, name = name or me, link = link })
        else
            table.insert(broken, key)
        end
    end
    local first, second = TEST_MEMBERS[1], TEST_MEMBERS[2]
    Add("LOOT_ROLL_WON", first.lootName, Pick(1))
    Add("LOOT_ITEM", first.lootName, Pick(1))               -- 위 주사위 줄과 짝: 한 번만 센다
    Add("LOOT_ITEM", second.lootName, Pick(2))
    Add("LOOT_ITEM_SELF", nil, Pick(3))
    Add("LOOT_ROLL_YOU_WON", nil, Pick(4))
    Add("LOOT_ITEM_MULTIPLE", TEST_MEMBERS[3].name, Pick(5), 2)
    Add("LOOT_ITEM", TEST_MEMBERS[4].name, boe[1])          -- 착귀: 세지 않는다
    if raid then
        -- 40명 공격대: 5~30번은 한 개씩, 6번은 세 개 더(격자 칸의 +N), 31번부터는 무득(노란 칸).
        for index = 5, 30 do
            Add("LOOT_ITEM", TEST_MEMBERS[index].name, Pick(index + 1))
        end
        for extra = 1, 3 do
            Add("LOOT_ITEM", TEST_MEMBERS[6].name, Pick(31 + extra))
        end
    end
    return lines, broken
end

-- 공격대 테스트 예시(2026-12-06 부른 대로 셈): 모든 템을 내가 나눈 템(dist)으로 치고 주특으로 부른다. 그 가운데
-- 사람마다 첫 템만 바꾼다: 내 템은 보관(보), 6번 사람은 부특 판(부), 7번은 전원 판(흐림), 8번은 부른 판 없음
-- (흐림), 9번은 부른 판 없이 손으로 1득(밝음). 배지와 밝기, 득 수가 바뀌는 것을 본다.
function view.TestRaidMarks(session)
    local me = view.Me()
    local function Key(index)
        return KeyOf(TEST_MEMBERS[index].name)
    end
    local first = {}
    for _, item in ipairs(session.items) do
        item.dist, item.call = true, "main"
        if not first[item.owner] then
            first[item.owner] = true
            if item.owner == me then
                item.held, item.wasHeld = true, true
            elseif item.owner == Key(6) then
                item.call = "off"
            elseif item.owner == Key(7) then
                item.call = "all"
            elseif item.owner == Key(8) then
                item.call = nil
            elseif item.owner == Key(9) then
                item.call, item.manual = nil, true
            end
        end
    end
end

local function RunTest(raid)
    if not frame then
        CreateWindow()
    end
    local session = {
        test = true, started = time(), lastActive = time(),
        mapName = raid and L.testRaid or L.testDungeon, kind = raid and "raid" or "party",
        members = {}, items = {},
    }
    local slot = 0
    local function Join(name, class, absent)
        local key = KeyOf(name)
        if key then
            local member = MemberOf(session, key)
            NoteName(member, name)
            slot = slot + 1
            -- 파티 순서: 들어온 차례. 공격대 테스트는 5명씩 파티로 나눠(2026-12-07) 번호가 실제 공격대처럼 매겨진다
            -- (나간 가짜 파티원이 있는 4파티는 16~19, 5파티는 21부터). 모의 시험: test_member_numbers.py (fake_slot)
            member.class, member.absent = class, absent
            member.slot = raid and math.ceil(slot / 5) * 100 + slot or slot
        end
    end
    local _, myClass = UnitClass("player")
    Join(UnitName("player"), Plain(myClass))
    for index = 1, raid and #TEST_MEMBERS or TEST_PARTY_SIZE do
        local member = TEST_MEMBERS[index]
        Join(member.name, member.class, member.absent)
    end

    -- 선입 예시: Jiho는 이번에 얻어서 자동으로 선입 표시되고, 바람은 아직 안 나왔고, 구름은 메모다.
    local bop, boe, all = SortOwnItems()
    local Pick = TestPool(bop, boe, all)
    local function Claim(member, link, note)
        if link or note then
            table.insert(ClaimsOf(session), {
                owner = KeyOf(member.name), name = member.name, class = member.class,
                link = link, id = link and tonumber(link:match("item:(%d+)")) or nil, note = note, at = time(),
            })
        end
    end
    Claim(TEST_MEMBERS[2], Pick(2))
    Claim(TEST_MEMBERS[4], Pick(11))
    Claim(TEST_MEMBERS[3], nil, L.testNote)

    testSession = session
    claimWho = nil
    viewIndex, scrollOffset = 0, 0
    ReleaseOrder()
    frame:Show()
    Refresh()

    local lines, broken = TestLines(Pick, boe, raid)
    local result = { added = 0, claimed = 0, paired = 0, skipped = 0, failed = {} }
    local pending, finished = #lines, false

    -- 모든 줄을 처리한 뒤 한 번만 결과를 알린다(템 정보를 기다리는 줄이 있으면 그 뒤에).
    local function Finish()
        if finished or pending > 0 then
            return
        end
        finished = true
        local function Line(text)
            print("    " .. text)
        end
        Say(string.format(L.testMade, #lines))
        Line(L.hintTest)                  -- 2026-11-23 전에는 창 아래 도움말 줄에 있었다
        if #lines == 0 and #broken == 0 then
            Line(L.testNoItems)
        elseif #result.failed == 0 and #broken == 0 then
            Line(L.testParseOk)
        elseif #result.failed > 0 then
            Line(string.format(L.testParseFailed, #result.failed))
            for _, text in ipairs(result.failed) do
                Line((text:gsub("|", "||")))
            end
        end
        for _, key in ipairs(broken) do
            Line(string.format(L.testBroken, key))
        end
        Line(string.format(L.testCounts, result.added - result.claimed, result.claimed))
        Line(string.format(L.testPairs, result.paired, result.skipped))
        if result.example then
            Line(string.format(L.testExample, result.example))
        end
        if #bop == 0 then
            Line(L.testNoBop)
        end
        if raid then
            view.TestRaidMarks(session)   -- 공격대 예시(2026-12-06): 주특, 보관, 부특 판, 전원 판, 부른 판 없음, 손으로 1득
            Refresh()
            Line(string.format(L.testRaidMarks, Short(TEST_MEMBERS[6].name) or "?", Short(TEST_MEMBERS[7].name) or "?",
                Short(TEST_MEMBERS[8].name) or "?", Short(TEST_MEMBERS[9].name) or "?"))
        end
        Line(string.format(L.testReserves, #ClaimsOf(session)))
        Line(L.testEnds)
        Line(L.testRealToo)
    end

    for _, line in ipairs(lines) do
        local name, link, via = ParseLoot(line.text)
        if link and link == line.link and KeyOf(name) == KeyOf(line.name) then
            AddLoot(session, name, link, via, function(outcome, note, claimed)
                result[outcome] = result[outcome] + 1
                if claimed then
                    result.claimed = result.claimed + 1
                end
                if outcome == "added" and not result.example then
                    result.example = note
                end
                pending = pending - 1
                Finish()
            end)
        else
            table.insert(result.failed, line.text)
            pending = pending - 1
        end
    end
    Finish()
    -- Rolls.lua(주사위)와 GameRolls.lua(전리품 주사위)도 같은 길로 시험한다.
    for _, run in ipairs(ns.onTest or {}) do
        run(session, Pick)
    end
end

-------------------------------------------------------------------------------
-- 미니맵 버튼(LibDBIcon, BugSack에 들어 있는 것과 같은 판). 엘스미어 미니맵은 이런 버튼을
-- 모아 버튼 모음에 넣는다. 왼쪽 클릭: 창, 오른쪽 클릭: 선입 칸, 툴팁: 지금 기록 요약.
-------------------------------------------------------------------------------
local MINIMAP_NAME = "LootLedger"              -- 버튼 프레임 이름은 LibDBIcon10_LootLedger(엘스미어 미니맵 목록에 보이는 이름)

local function MinimapIcon()
    return LibStub and LibStub("LibDBIcon-1.0", true)
end

local function MinimapTooltip(tooltip)
    tooltip:AddLine(TITLE)
    local session = db.session
    if session then
        local noGain = 0
        for _, entry in ipairs(BuildRows(session)) do
            if entry.count == 0 and entry.present then
                noGain = noGain + 1
            end
        end
        tooltip:AddLine(session.mapName or L.beforeDungeon, 1, 1, 1)
        tooltip:AddLine(string.format(L.wonTotal, CountAll(session)) .. "  ·  " .. string.format(L.noLootN, noGain), 1, 1, 1)
    else
        tooltip:AddLine(L.noRecordYet, 0.7, 0.7, 0.7)
    end
    tooltip:AddLine(" ")
    tooltip:AddLine(L.minimapClick, 0.5, 0.8, 1)
    tooltip:AddLine(L.minimapRightClick, 0.5, 0.8, 1)
end

local function CreateMinimapButton()
    local broker = LibStub and LibStub("LibDataBroker-1.1", true)
    local icon = MinimapIcon()
    if not (broker and icon) or icon:IsRegistered(MINIMAP_NAME) then
        return
    end
    db.minimap = db.minimap or {}
    local launcher = broker:NewDataObject(MINIMAP_NAME, {
        type = "launcher",
        text = TITLE,
        icon = "Interface\\Icons\\INV_Misc_Bag_10",
        OnClick = function(_, mouseButton)
            if mouseButton == "RightButton" then
                ToggleClaims()
            else
                LootCount_Toggle()
            end
        end,
        OnTooltipShow = MinimapTooltip,
    })
    icon:Register(MINIMAP_NAME, launcher, db.minimap)
end

local function SetMinimapShown(shown)
    db.minimap = db.minimap or {}
    db.minimap.hide = not shown or nil
    local icon = MinimapIcon()
    if icon then
        if shown then
            icon:Show(MINIMAP_NAME)
        else
            icon:Hide(MINIMAP_NAME)
        end
    end
end

-------------------------------------------------------------------------------
-- 설정 > 애드온 > 획득 기록: 바로가기 버튼, 알림 켜고 끄기, 명령어 안내.
-- 버튼은 블리자드 설정 창을 먼저 닫고 다음 프레임에 이 애드온 창을 연다(EllesmereUI와 같은 방식).
-- 화면은 만들 때 다 채운다. 설정 창이 처음 보일 때 OnShow만으로는 비어 보인다는
-- ForeverDungeonJournal의 메모를 따랐다.
-------------------------------------------------------------------------------
local KEYBINDING_PATH = (KEY_BINDINGS or L.keyBindings) .. " > " .. (ADDONS or L.addOns) .. " > " .. LIST_TITLE

local function FromSettings(action)
    return function()
        if InCombatLockdown() then
            Say(L.settingsInCombat)
            return
        end
        if SettingsPanel and SettingsPanel:IsShown() then
            HideUIPanel(SettingsPanel)
        end
        C_Timer.After(0, action)
    end
end

local function OpenWindow()
    if not (frame and frame:IsShown()) then
        LootCount_Toggle()
    end
end

local function OpenClaims()
    if not (claimUI.panel and claimUI.panel:IsVisible()) then
        ToggleClaims()
    end
end

local function ResetPosition()
    db.position = nil
    if frame then
        frame:ClearAllPoints()
        frame:SetPoint(DEFAULT_POSITION.point, UIParent, DEFAULT_POSITION.relPoint, DEFAULT_POSITION.x, DEFAULT_POSITION.y)
    end
    Say(L.positionReset)
end

local function CreateSettingsPage()
    local canvas = Settings and Settings.RegisterCanvasLayoutCategory and Settings.RegisterAddOnCategory
    if not canvas and not InterfaceOptions_AddCategory then
        return
    end
    local page = CreateFrame("Frame")
    page.name = LIST_TITLE

    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(TITLE)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.aboutText)

    -- 바로가기: 누르면 이 설정 창을 닫고 연다.
    local shortcuts = {
        { L.btnOpenWindow, OpenWindow },
        { L.btnOpenReserves, OpenClaims },
        { L.btnTestParty, function() RunTest(false) end },
        { L.btnTestRaid, function() RunTest(true) end },
    }
    local firstButton, previous
    for _, shortcut in ipairs(shortcuts) do
        local button = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
        button:SetSize(120, 24)
        button:SetText(shortcut[1])
        button:SetScript("OnClick", FromSettings(shortcut[2]))
        if previous then
            button:SetPoint("LEFT", previous, "RIGHT", 8, 0)
        else
            button:SetPoint("TOPLEFT", about, "BOTTOMLEFT", 0, -16)
            firstButton = button
        end
        previous = button
    end

    local options = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    options:SetPoint("TOPLEFT", firstButton, "BOTTOMLEFT", 0, -24)
    options:SetText(L.optionsTitle)
    local notify = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    notify:SetSize(26, 26)
    notify:SetPoint("TOPLEFT", options, "BOTTOMLEFT", -4, -6)
    notify:SetScript("OnClick", function(self)
        db.notify = self:GetChecked() and true or false
    end)
    local notifyLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    notifyLabel:SetPoint("LEFT", notify, "RIGHT", 4, 0)
    notifyLabel:SetText(L.notifyOption)
    local notifyNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    notifyNote:SetPoint("TOPLEFT", notifyLabel, "BOTTOMLEFT", 0, -4)
    notifyNote:SetTextColor(0.7, 0.7, 0.7)
    notifyNote:SetText(L.notifyOptionNote)
    local minimap = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    minimap:SetSize(26, 26)
    minimap:SetPoint("TOPLEFT", notify, "BOTTOMLEFT", 0, -14)
    minimap:SetScript("OnClick", function(self)
        SetMinimapShown(self:GetChecked() and true or false)
    end)
    local minimapLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    minimapLabel:SetPoint("LEFT", minimap, "RIGHT", 4, 0)
    minimapLabel:SetText(L.minimapOption)
    local minimapNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    minimapNote:SetPoint("TOPLEFT", minimapLabel, "BOTTOMLEFT", 0, -4)
    minimapNote:SetTextColor(0.7, 0.7, 0.7)
    minimapNote:SetText(L.minimapOptionNote)
    local reset = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    reset:SetSize(160, 24)
    reset:SetPoint("TOPLEFT", minimap, "BOTTOMLEFT", 4, -20)
    reset:SetText(L.btnResetPosition)
    reset:SetScript("OnClick", ResetPosition)

    -- 명령어: 왼쪽 칸(명령)과 오른쪽 칸(설명)을 같은 줄 간격으로 맞춘다.
    local commands = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    commands:SetPoint("TOPLEFT", reset, "BOTTOMLEFT", 0, -24)
    commands:SetText(L.commandsTitle)
    local left = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    left:SetPoint("TOPLEFT", commands, "BOTTOMLEFT", 0, -8)
    left:SetJustifyH("LEFT")
    left:SetSpacing(5)
    left:SetText(table.concat({ L.cmdToggle, L.cmdClaim, L.cmdShare, L.cmdReset, L.cmdNotify, L.cmdTest,
        L.cmdTestRaid }, "\n"))
    local right = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    right:SetPoint("TOPLEFT", left, "TOPLEFT", 140, 0)
    right:SetJustifyH("LEFT")
    right:SetSpacing(5)
    right:SetText(L.settingsCmdHelp)
    local keys = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    keys:SetPoint("TOPLEFT", left, "BOTTOMLEFT", 0, -16)
    keys:SetTextColor(0.7, 0.7, 0.7)
    keys:SetText(string.format(L.settingsKeys, KEYBINDING_PATH))

    local function Sync()
        notify:SetChecked(db.notify == true)
        minimap:SetChecked(not (db.minimap and db.minimap.hide))
    end
    Sync()
    page:SetScript("OnShow", Sync)
    if canvas then
        local category = Settings.RegisterCanvasLayoutCategory(page, LIST_TITLE)
        Settings.RegisterAddOnCategory(category)
        -- 다른 파일이 하위 화면(입장·룰 공지, 주사위)을 붙인다.
        for _, addPage in ipairs(ns.onSettings or {}) do
            addPage(category)
        end
    else
        InterfaceOptions_AddCategory(page)
    end
end

-------------------------------------------------------------------------------
-- 명령어와 이벤트
-------------------------------------------------------------------------------
-- 채팅창이 좁아도 꺾이지 않게 짧은 줄로 나눠 보여 준다.
local function ShowHelp()
    Say(L.commandsTitle)
    local function Line(command, text)
        print("    |cffffd100" .. command .. "|r  " .. text)
    end
    Line(L.cmdToggle, L.helpToggle)
    Line(L.cmdShare, L.helpShare)
    Line(L.cmdReset, L.helpReset)
    Line(L.cmdClaim, L.helpClaim)
    Line(L.cmdNotify, string.format(L.helpNotify, db.notify and L.stateOn or L.stateOff))
    Line(L.cmdMinimap, L.helpMinimap)
    Line(L.cmdTest, L.helpTest)
    Line(L.cmdTestRaid, L.helpTestRaid)
    for _, extra in ipairs(ns.help or {}) do
        Line(ns.IsKorean and extra.ko or extra.en, L[extra.key])
    end
    print("    " .. string.format(L.helpKeys, KEYBINDING_PATH))
    print("    " .. string.format(L.helpSettings, LIST_TITLE))
end

SLASH_LOOTCOUNT1 = "/득"
SLASH_LOOTCOUNT2 = "/lootledger"
SLASH_LOOTCOUNT3 = "/lootcount"   -- 예전 이름도 그대로 받는다
SlashCmdList.LOOTCOUNT = function(message)
    if not db then
        return
    end
    local command = strtrim(message or ""):lower()
    if command == "" then
        LootCount_Toggle()
    elseif command == "공지" or command == "공유" or command == "share" then
        ShareSummary()
    elseif command == "초기화" or command == "reset" or command == "새로" or command == "new" then
        AskNew()
    elseif command == "선입" or command == "claim" or command == "reserve" then
        ToggleClaims()
    elseif command == "미니맵" or command == "minimap" then
        local shown = db.minimap and db.minimap.hide == true
        SetMinimapShown(shown)
        Say(string.format(L.minimapState, shown and L.stateShown or L.stateHidden))
    elseif command:find("^테스트") or command:find("^test") then
        RunTest(command:find("공격대") ~= nil or command:find("raid") ~= nil)
    elseif command == "알림" or command == "notify" then
        db.notify = not db.notify
        Say(string.format(L.notifyState, db.notify and L.stateOn or L.stateOff))
    elseif ns.slash and ns.slash[command] then
        ns.slash[command]()                -- 다른 파일이 더한 명령(주사위, 룰)
    else                                  -- 도움·help와 모르는 말은 모두 명령어 안내
        ShowHelp()
    end
end

local events = CreateFrame("Frame")
events:RegisterEvent("ADDON_LOADED")
events:RegisterEvent("PLAYER_ENTERING_WORLD")
events:RegisterEvent("ZONE_CHANGED_NEW_AREA")
events:RegisterEvent("GROUP_ROSTER_UPDATE")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("PLAYER_TARGET_CHANGED")
events:RegisterEvent("NAME_PLATE_UNIT_ADDED")
events:SetScript("OnEvent", function(self, event, arg)
    if event == "ADDON_LOADED" then
        if arg == ADDON_NAME then
            LootCountDB = LootCountDB or {}
            db = LootCountDB
            db.history = db.history or {}
            db.nextClaims = db.nextClaims or {}
            DropResetTwins()
            if db.notify == nil then
                db.notify = true
            end
            for _, prepare in ipairs(ns.onLoaded or {}) do
                prepare(db)
            end
            CreateMinimapButton()
            CreateSettingsPage()
            self:UnregisterEvent("ADDON_LOADED")
        end
    elseif not db then
        return
    elseif event == "PLAYER_ENTERING_WORLD" or event == "ZONE_CHANGED_NEW_AREA" then
        if event == "PLAYER_ENTERING_WORLD" then
            view.SettleGroup()             -- 로딩 직후의 그룹 변화는 모집으로 보지 않는다
        end
        CheckInstance()
        copyCheckPending = InstanceInfo() ~= nil
        if event == "PLAYER_ENTERING_WORLD" then
            view.FillRolledBoe(db.session)    -- 이미 빠진 착귀를 전리품 주사위 기록에서 한 번 채운다(2026-12-08)
        end
        Refresh()
    elseif event == "GROUP_ROSTER_UPDATE" then
        CheckInstance()
        view.OnGroupChanged()              -- 던전 밖: 그룹이 모이면 새 판, 모집 중에는 명단 갱신(2026-12-07)
        Refresh()
    elseif event == "CHAT_MSG_LOOT" then
        OnLootChat(arg)
    elseif event == "PLAYER_TARGET_CHANGED" then
        CheckCopy("target")
    elseif event == "NAME_PLATE_UNIT_ADDED" then
        CheckCopy(arg)
    end
end)

-------------------------------------------------------------------------------
-- 다른 파일(Entry.lua: 입장 안내·룰 공지, Rolls.lua: 주사위, GameRolls.lua: 전리품 주사위,
-- MasterLoot.lua: 전리품 나누기, Trades.lua: 거래 기록)에 내보내는 것.
-- 이 파일은 지역 이름이 많아(루아 5.1은 한 함수에 200개까지) 새 기능을 따로 두고 ns로 잇는다.
-------------------------------------------------------------------------------
ns.EN, ns.KO, ns.L = EN, KO, L
ns.TITLE = TITLE
ns.IsKorean = GetLocale() == "koKR"
ns.STALE_SECONDS = STALE_SECONDS
ns.FONT = FONT
ns.GetDB = function()
    return db
end
ns.GetTestSession = function()
    return testSession
end
ns.TEST_MEMBERS = TEST_MEMBERS
ns.Say = Say
ns.Plain = Plain
ns.Short = Short
ns.KeyOf = KeyOf
ns.ColoredName = ColoredName
ns.MakePattern = MakePattern
ns.Match = Match
ns.FormatLine = FormatLine
ns.InstanceInfo = InstanceInfo
ns.BuildRows = BuildRows
ns.CountAll = CountAll
ns.PackLines = PackLines
ns.PackGroup = PackGroup
ns.SendLines = SendLines

-- 이 채팅 줄이 애드온이 방금(view.SENT_SECONDS초 안에) 올린 줄인지(Rolls.lua OnGroupChat, 2026-12-06)
ns.WasSent = function(text)
    local plain, now = view.PlainLine(text), GetTime()
    for _, entry in ipairs(view.sent) do
        if entry.plain == plain and now - entry.at <= view.SENT_SECONDS then
            return true
        end
    end
    return false
end
ns.ShareSummary = ShareSummary
ns.ShareClaims = ShareClaims
ns.ItemLink = ItemLink
ns.InsertLink = InsertLink
ns.Decorate = Decorate
ns.Divider = Divider
ns.NewText = NewText
ns.NewButton = NewButton
ns.HideTooltip = HideTooltip
ns.FromSettings = FromSettings
ns.OpenWindow = OpenWindow
ns.ViewedSession = ViewedSession       -- 본 창에서 보고 있는 기록(테스트 중이면 테스트 기록)
ns.MainFrame = function()             -- Dock.lua: 붙는 창을 이 창 오른쪽에 붙인다(없으면 숨긴 채로 만든다)
    if not frame then
        CreateWindow()
    end
    return frame
end
ns.AskNew = AskNew
ns.Refresh = function()
    Refresh()
end
ns.ResetView = function()
    viewIndex, scrollOffset = 0, 0
    ReleaseOrder()
end

-- Rolls.lua(주사위 판 종류·승자, [부르기])와 잇는 곳(2026-12-03 공격대 지원). test면 테스트 기록을 본다.
local function ActiveSession(test)
    if test then
        return testSession
    end
    return db.session
end

local function LinkID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

ns.MyKey = view.Me
ns.MatchClaim = MatchClaim            -- Trades.lua: 거래로 넘긴 템을 받은 사람의 선입과 맞춘다

-- 채팅으로 부른 판(2026-12-06): 그 템의 내 기록(MarkTarget, 보관 먼저)에 부른 판을 붙이고 그 기록과 부르기 전
-- 값(view.CallState)을 돌려준다. 없으면 nil. 모의 시험: tests/LootCount/test_count_by_call.py (mark_call)
ns.MarkCall = function(link, kind, test)
    local session, id = ActiveSession(test), LinkID(link)
    local target = session and id and view.MarkTarget(session, id, false)
    if not target then
        return nil
    end
    local before = view.CallState(target)
    view.SetCall(target, kind)
    Refresh()
    return target, before
end

-- 고른 기록에 부른 판을 붙인다([부르기], 판 종류 버튼). 부르기 전 값을 돌려준다.
ns.SetCall = function(item, kind)
    local before = view.CallState(item)
    view.SetCall(item, kind)
    Refresh()
    return before
end

-- 기록을 부르기 전 값으로 되살린다(주사위 창에서 판의 템을 바꿀 때 그 판이 부른 앞 템 기록, Rolls.lua ChangeItem).
ns.RestoreCall = function(item, before)
    before = before or {}
    item.call, item.manual, item.noCount, item.offspec = before.call, before.manual, before.noCount, before.offspec
    Refresh()
end

-- 그 템 판에서 내가 이겼을 때: 그 템의 내 보관 기록 하나를 푼다(득은 부른 판대로). 푼 기록이 있으면 true.
ns.ResolveHeld = function(link, test)
    local session, id = ActiveSession(test), LinkID(link)
    local target = session and id and view.MarkTarget(session, id, true)
    if not target then
        return false
    end
    target.held = nil
    Refresh()
    return true
end

-- [부르기] 목록: 지금 기록에서 내 몫인 템(판 기록 없는 것). 보관인 템 먼저, 그 안에서 새것부터.
-- 모의 시험: tests/LootCount/test_raid_rolls.py (my_items)
ns.MyItems = function(test)
    local session, held, other = ActiveSession(test), {}, {}
    if session then
        local me = view.Me()
        for index = #session.items, 1, -1 do
            local item = session.items[index]
            if item.owner == me and not item.sale then
                table.insert(item.held and held or other, item)
            end
        end
    end
    for _, item in ipairs(other) do
        table.insert(held, item)
    end
    return held
end

-- 지금 기록이 공격대 기록인지(주사위 창 줄 수, 부르는 글)
ns.IsRaidRecord = function(test)
    local session = ActiveSession(test)
    return session ~= nil and session.kind == "raid"
end
