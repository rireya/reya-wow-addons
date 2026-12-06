-- Loot Ledger · 전리품 주사위: 게임의 주사위 창에서 누가 무엇을 눌렀는지와 주사위 숫자를 모은다.
-- 읽는 곳(앞의 것일수록 자세하다):
-- 1) 게임의 전리품 기록(LOOT_HISTORY_UPDATE_DROP, C_LootHistory.GetSortedInfoForDrop). 템마다
--    사람별 선택과 숫자가 들어 있다. 엘스미어 Forever 모듈(LootFeed)이 이 클라이언트에서 쓰는 기능이다.
-- 2) 전리품 채팅 줄(CHAT_MSG_LOOT). 게임의 문구로 패턴을 만들어 읽는다(한국어·영어 모두).
--    이 클라이언트의 주사위 문구는 앞에 전리품 기록 링크가 붙어 인자가 하나 더 있다(기록 번호).
--    LootCount.lua의 Match가 그 인자를 빼 주므로 아래 인자 번호는 영어 문구 순서 그대로다.
-- 3) 내 주사위 창이 뜰 때(START_LOOT_ROLL)의 템.
-- 한 템을 두고 한 번 굴리는 것을 "판"으로 묶는다. 기록 중인 던전이면 판을 그 기록(session.rolls)에
-- 남겨 본 창의 템 툴팁에도 보이고, 기록 밖이면 이 창에만 잠깐 보인다.
-- 창은 같이 굴린 판(한 넴드에서 함께 나온 템)을 "묶음"으로 한 화면에 보여 준다(Batches).
-- 아무도 입찰·차비·포기를 고르지 않은 판(전리품 담당자가 나눠 준 템 등)은 창과 툴팁에 내지 않는다.
-- 숨김 값(issecretvalue)은 건드리지 않는다. LootCount.lua가 ns로 내보낸 함수를 쓴다.
local _, ns = ...
local L = ns.L

local WIDTH = 360                     -- 템 줄에 템 이름, 결과, [공지]가 함께 들어가게
local HEADER = 50
local FOOTER = 34
local ITEM_LINE = 18                  -- 템 덩어리의 첫 줄(아이콘, 템, 결과)
local BLOCK_GAP = 6                   -- 템 덩어리 사이
local MAX_BLOCKS = 8                  -- 한 묶음에서 창에 그리는 템 수(넘치면 수만 쓴다)
local GROUP_SECONDS = 10              -- 앞 판과 이만큼 안에 시작된 판은 같은 묶음이다
local MENU_ROWS = 20                  -- 굴린 템 목록이 이보다 길면 스크롤한다
local MAX_DROPS = 60                  -- 기록 하나에 남기는 판 수
local MATCH_SECONDS = 300             -- 같은 템의 줄을 같은 판으로 묶는 시간
local LATE_SECONDS = 60               -- 끝난 판에 승자 줄이 늦게 와도 그 판으로 본다
local STALE_SECONDS = 300             -- 이만큼 지나도 결과가 없으면 결과를 받지 못한 판이다
local TOOLTIP_SECONDS = 600           -- 본 창의 템과 판을 이을 때 허용하는 시간 차
local NAMES_PER_LINE = 4              -- 툴팁 한 줄에 넣는 이름 수
local HISTORY_KEEP_SECONDS = 1800     -- 전리품 기록 번호로 같은 판을 다시 찾는 시간
local QUESTION_ICON = 134400          -- 템 아이콘을 모를 때 쓰는 물음표
local DEFAULT_POSITION = { point = "TOP", relPoint = "TOP", x = 340, y = -160 }
-- 저절로 닫기와 템마다 토스트(2026-12-06, 설계: docs/LootCount/plans/2026-12-06-loot-roll-autoclose-toast-design.md)
-- 모의 시험: tests/LootCount/test_loot_roll_toast.py
local AUTO_CLOSE_DEFAULT = 10         -- 묶음이 모두 끝난 뒤 저절로 뜬 창을 닫기까지(초). db.lootRollAutoClose, 0은 끄기
local AUTO_CLOSE_CHOICES = { 0, 5, 10, 30 }
local MOUSE_GRACE = 2                 -- 마우스를 창에서 뗀 뒤 더 기다리는 초
local TOAST_RECENT = 30               -- 끝난 지 이만큼(초) 안의 판만 토스트로 띄운다(늦게 받은 지난 결과는 빼려고)
local TOAST_SECONDS, TOAST_FADE, MAX_TOASTS = 8, 0.5, 5
-- 템 이름 칸 180, 나머지(194)는 오른쪽 맞춤 결과 칸. 2026-12-06 잼: "Corvin Ashby (마력 추출 100)" 172/194,
-- "[에테르 칼날]" 75/180. 처음 360폭(결과 138)에서는 "이름 성 (마력 추출 100)"이 넘쳤다.
local TOAST_WIDTH, TOAST_HEIGHT, TOAST_GAP = 420, 28, 4
local TOAST_ITEM_W = 180
local TOAST_POSITION = { point = "TOP", relPoint = "TOP", x = 0, y = -200 }
-- 줄 순서와 글자색. unknown: 채팅의 승자 줄처럼 무엇을 골랐는지 모르는 사람.
local CHOICES = { "need", "transmog", "greed", "de", "pass", "wait", "unknown" }
local CHOICE_ORDER = {}
for index, choice in ipairs(CHOICES) do
    CHOICE_ORDER[choice] = index
end
local CHOICE_COLOR = {
    need = "ff4dff4d", transmog = "ffd98cff", greed = "ffffd100", de = "ff80bfff",
    pass = "ff999999", wait = "ff808080", unknown = "ff808080",
}
-- Enum.EncounterLootDropRollState가 없을 때 쓰는 값(리테일과 같다).
local STATE_DEFAULT = { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 }

-- 주사위 채팅 줄: { 문구 이름, 뜻, 고른 것, 인자 번호, 내 줄인지 }.
-- 인자 번호는 게임이 문구에 넣는 순서다(순서 바뀐 %1$s 형식은 MakePattern이, 앞의 전리품 기록 번호는
-- Match가 맞춰 준다).
-- 위에서부터 맞춰 보므로 더 긴 문구가 먼저다: "자동으로 포기"가 "포기"보다, "모두 포기"가 "포기"보다,
-- 숫자 붙은 승자 줄이 승자 줄보다, 내 줄이 남의 줄보다 먼저다. 이 클라이언트에 없는 문구는 건너뛴다.
-- 템 자리에 잡힌 글은 링크로 시작해야 한다: 한국어 내 줄 문구가 템으로 시작하면 "구름님이 [템] …"
-- 같은 남의 줄도 맞아 버리므로, 그런 줄은 다음 문구로 넘긴다(ParseLine).
local LINE_FORMATS = {
    { "LOOT_ROLL_PASSED_SELF_AUTO", "choice", "pass", { link = 1 }, true },
    { "LOOT_ROLL_PASSED_AUTO", "choice", "pass", { name = 1, link = 2 } },
    { "LOOT_ROLL_PASSED_AUTO_FEMALE", "choice", "pass", { name = 1, link = 2 } },
    { "LOOT_ROLL_ALL_PASSED", "allpassed", nil, { link = 1 } },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "won", "need", { roll = 1, link = 2 }, true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "won", "greed", { roll = 1, link = 2 }, true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG", "won", "transmog", { roll = 1, link = 2 }, true },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_DE", "won", "de", { roll = 1, link = 2 }, true },
    { "LOOT_ROLL_WON_NO_SPAM_NEED", "won", "need", { name = 1, roll = 2, link = 3 } },
    { "LOOT_ROLL_WON_NO_SPAM_GREED", "won", "greed", { name = 1, roll = 2, link = 3 } },
    { "LOOT_ROLL_WON_NO_SPAM_TRANSMOG", "won", "transmog", { name = 1, roll = 2, link = 3 } },
    { "LOOT_ROLL_WON_NO_SPAM_DE", "won", "de", { name = 1, roll = 2, link = 3 } },
    { "LOOT_ROLL_ROLLED_NEED_ROLE_BONUS", "rolled", "need", { roll = 1, link = 2, name = 3 } },
    { "LOOT_ROLL_ROLLED_NEED", "rolled", "need", { roll = 1, link = 2, name = 3 } },
    { "LOOT_ROLL_ROLLED_GREED", "rolled", "greed", { roll = 1, link = 2, name = 3 } },
    { "LOOT_ROLL_ROLLED_TRANSMOG", "rolled", "transmog", { roll = 1, link = 2, name = 3 } },
    { "LOOT_ROLL_ROLLED_DE", "rolled", "de", { roll = 1, link = 2, name = 3 } },
    { "LOOT_ROLL_NEED_SELF", "choice", "need", { link = 1 }, true },
    { "LOOT_ROLL_GREED_SELF", "choice", "greed", { link = 1 }, true },
    { "LOOT_ROLL_TRANSMOG_SELF", "choice", "transmog", { link = 1 }, true },
    { "LOOT_ROLL_DISENCHANT_SELF", "choice", "de", { link = 1 }, true },
    { "LOOT_ROLL_PASSED_SELF", "choice", "pass", { link = 1 }, true },
    { "LOOT_ROLL_NEED", "choice", "need", { name = 1, link = 2 } },
    { "LOOT_ROLL_GREED", "choice", "greed", { name = 1, link = 2 } },
    { "LOOT_ROLL_TRANSMOG", "choice", "transmog", { name = 1, link = 2 } },
    { "LOOT_ROLL_DISENCHANT", "choice", "de", { name = 1, link = 2 } },
    { "LOOT_ROLL_PASSED", "choice", "pass", { name = 1, link = 2 } },
    { "LOOT_ROLL_YOU_WON", "won", nil, { link = 1 }, true },
    { "LOOT_ROLL_WON", "won", nil, { name = 1, link = 2 } },
}

-- In-game text: English by default, Korean on a koKR client.
local EN = {
    LR_TITLE = "Loot rolls",
    LR_EMPTY = "No loot rolls yet.\nWhen a Need/Greed window pops up\nin your group, it shows up here.",
    LR_NO_PLAYERS = "Nobody's choice is known yet.",
    LR_CHOICE_need = "Need",
    LR_CHOICE_transmog = "Transmog",
    LR_CHOICE_greed = "Greed",
    LR_CHOICE_de = "Disenchant",
    LR_CHOICE_pass = "Pass",
    LR_CHOICE_wait = "Deciding",
    LR_CHOICE_none = "No choice",
    LR_CHOICE_unknown = "Unknown",
    LR_WON = "won",
    LR_BLOCK_ROLLING = "Rolling %d/%d",
    LR_MORE_ITEMS = "+%d items not shown",
    LR_RESULT_WINNER = "Winner: %s (%s)",
    LR_RESULT_WINNER_ONLY = "Winner: %s",
    LR_RESULT_ALL_PASSED = "Everyone passed",
    LR_RESULT_TIE = "Tie: rolling again",
    LR_RESULT_NONE = "No winner yet",
    LR_SOURCE_HISTORY = "Read from the game's loot history",
    LR_SOURCE_CHAT = "Read from chat lines",
    LR_SOURCE_TEST_HISTORY = "Test example, as read from loot history",
    LR_SOURCE_TEST_CHAT = "Test example, as read from chat lines",
    LR_SOURCE_MIXED = "Read from loot history and chat lines",
    LR_SOURCE_TEST_MIXED = "Test example, from loot history and chat lines",
    LR_PICK_TITLE = "Rolled items",
    LR_PICK_CLICK = "Click: list of rolled items",
    LR_PICK_SHIFT = "Shift-click: link it in chat",
    LR_PICK_WON = "%s won (%s)",
    LR_PICK_WON_ONLY = "%s won",
    LR_PICK_TIE = "Tie",
    LR_PICK_DONE = "Finished",
    LR_PICK_STALE = "No result",
    LR_PICK_ROLLING = "Rolling",
    LR_PICK_ONE = "1 item",
    LR_PICK_ITEMS = "%d items",
    LR_PICK_MORE = "%s and %d more",
    LR_CLOSE = "Close",
    LR_ANNOUNCE = "Announce",
    LR_ANNOUNCE_TIP = "Posts the results of every item shown to party or raid chat.",
    LR_ANNOUNCE_TIP2 = "Each item gets its link, then one line per choice (winner first).",
    LR_ANNOUNCE_TIP3 = "To post one item, use [Post] on its line.",
    LR_ANNOUNCE_ONE = "Post",
    LR_ANNOUNCE_ONE_TITLE = "Post this item",
    LR_ANNOUNCE_ONE_TIP = "Posts this item's result and its Need/Greed/Pass",
    LR_ANNOUNCE_ONE_TIP2 = "lines to party or raid chat.",
    LR_LINE_ALL_PASSED = "%s · everyone passed",
    LR_LINE_TIE = "%s · tied, rolling again",
    LR_LINE_ROLLING = "%s · still rolling (%d/%d chose)",
    LR_LINE_ROLLING_CHAT = "%s · still rolling",
    LR_LINE_STALE = "%s · no result came in",
    LR_DETAIL_WON = "Won: %s (%s)",
    LR_DETAIL_WON_ONLY = "Won: %s",
    LR_PEOPLE = "%d players",
    LR_IN_COMBAT = "Announce after combat.",
    LR_NO_RESULT = "Nothing to announce yet.",
    LR_TIP_HEAD = "Need/Greed/Pass",
    LR_TIP_CHAT_ONLY = "Only some choices came in.",
    LR_REAL_READ = "Real loot roll line read: %s",
    LR_HISTORY_READ = "Loot history read: %s %s",
    LR_TEST_RESULT = "Need/Greed lines: %d of %d read",
    LR_TEST_API_YES = "Loot history: available (others' choices and rolls too)",
    LR_TEST_API_NO = "Loot history: missing (reading chat lines only)",
    LR_TEST_NO_ITEM = "No item to test the loot roll window with.",
    LR_TEST_BOSS = "Test boss",
    LR_POSITION_RESET = "Moved the loot roll window and its result toasts back to their first spots.",
    LR_TOAST_TIP_CLICK = "Click: show it in the loot roll window",
    LR_TOAST_TIP_RIGHT = "Right-click: close  ·  Drag: move the toasts",
    HELP_LOOT_ROLLS = "Open the loot roll window",
    SETTINGS_LR_NAME = "Loot rolls",
    SETTINGS_LR_ABOUT = "Shows who picked Need, Greed or Pass in the game's\nloot roll window, and what each one rolled.\n"
        .. "Items that dropped together show in one window.",
    SETTINGS_LR_POPUP = "Show the window when a loot roll starts",
    SETTINGS_LR_AUTOCLOSE = "Close the window after everyone has rolled",
    SETTINGS_LR_AUTOCLOSE_OFF = "Off",
    SETTINGS_LR_SECONDS = "%ds",
    SETTINGS_LR_AUTOCLOSE_NOTE = "Only a window that opened by itself, once every item from that boss is decided.\n"
        .. "It waits while the mouse is over it.",
    SETTINGS_LR_TOAST = "Show a toast for each item when everyone has rolled",
    SETTINGS_LR_TOAST_NOTE = "Who got which item and how (Need, Greed …), for 8 seconds.\n"
        .. "Not shown in the gold-run view.",
    SETTINGS_LR_GROW = "Toasts stack",
    SETTINGS_LR_GROW_down = "Down",
    SETTINGS_LR_GROW_up = "Up",
    SETTINGS_LR_GROW_NOTE = "New toasts attach below or above the first one, which stays put.\n"
        .. "Drag a toast to move the first spot.",
    SETTINGS_LR_NOTES = "Choices and rolls come from the game's loot history\n"
        .. "and from the loot roll lines in chat.\n"
        .. "You see as much as the game reports.\n"
        .. "Hover an item in the main window to see how it was rolled.",
    SETTINGS_LR_OPEN = "Open window",
    SETTINGS_LR_RESET = "Reset window position",
}
local KO = {
    LR_TITLE = "전리품 주사위",
    LR_EMPTY = "아직 전리품 주사위가 없습니다.\n파티에서 입찰/차비/포기 창이 뜨면\n여기에 나옵니다.",
    LR_NO_PLAYERS = "아직 누가 무엇을 골랐는지 모릅니다.",
    LR_CHOICE_need = "입찰",
    LR_CHOICE_transmog = "형상변환",
    LR_CHOICE_greed = "차비",
    LR_CHOICE_de = "마력 추출",
    LR_CHOICE_pass = "포기",
    LR_CHOICE_wait = "고민 중",
    LR_CHOICE_none = "선택 안 함",
    LR_CHOICE_unknown = "모름",
    LR_WON = "획득",
    LR_BLOCK_ROLLING = "굴리는 중 %d/%d",
    LR_MORE_ITEMS = "템 %d개 더 있음",
    LR_RESULT_WINNER = "승자: %s (%s)",
    LR_RESULT_WINNER_ONLY = "승자: %s",
    LR_RESULT_ALL_PASSED = "모두 포기",
    LR_RESULT_TIE = "동점: 다시 굴리는 중",
    LR_RESULT_NONE = "아직 승자 없음",
    LR_SOURCE_HISTORY = "게임의 전리품 기록에서 읽음",
    LR_SOURCE_CHAT = "채팅 줄에서 읽음",
    LR_SOURCE_TEST_HISTORY = "테스트 예시 · 전리품 기록으로 읽은 모습",
    LR_SOURCE_TEST_CHAT = "테스트 예시 · 채팅 줄로 읽은 모습",
    LR_SOURCE_MIXED = "전리품 기록과 채팅 줄에서 읽음",
    LR_SOURCE_TEST_MIXED = "테스트 예시 · 전리품 기록과 채팅 줄로 읽은 모습",
    LR_PICK_TITLE = "굴린 템 목록",
    LR_PICK_CLICK = "클릭: 굴린 템 목록",
    LR_PICK_SHIFT = "Shift+클릭: 채팅에 링크",
    LR_PICK_WON = "%s 획득 (%s)",
    LR_PICK_WON_ONLY = "%s 획득",
    LR_PICK_TIE = "동점",
    LR_PICK_DONE = "끝",
    LR_PICK_STALE = "결과 없음",
    LR_PICK_ROLLING = "굴리는 중",
    LR_PICK_ONE = "템 1개",
    LR_PICK_ITEMS = "템 %d개",
    LR_PICK_MORE = "%s 외 %d개",
    LR_CLOSE = "닫기",
    LR_ANNOUNCE = "결과 공지",
    LR_ANNOUNCE_TIP = "보이는 템 모두의 결과를 파티·공격대 채팅에 올립니다.",
    LR_ANNOUNCE_TIP2 = "템마다 템 한 줄, 그다음 입찰·차비·포기를 한 줄씩(가져간 사람이 맨 앞) 올립니다.",
    LR_ANNOUNCE_TIP3 = "한 템만 올리려면 그 템 줄의 [공지]를 누르세요.",
    LR_ANNOUNCE_ONE = "공지",
    LR_ANNOUNCE_ONE_TITLE = "이 템 공지",
    LR_ANNOUNCE_ONE_TIP = "이 템의 결과와 입찰·차비·포기를",
    LR_ANNOUNCE_ONE_TIP2 = "파티·공격대 채팅에 올립니다.",
    LR_LINE_ALL_PASSED = "%s · 모두 포기",
    LR_LINE_TIE = "%s · 동점이라 다시 굴리는 중",
    LR_LINE_ROLLING = "%s · 굴리는 중 (%d/%d명 선택)",
    LR_LINE_ROLLING_CHAT = "%s · 굴리는 중",
    LR_LINE_STALE = "%s · 결과를 받지 못함",
    LR_DETAIL_WON = "획득: %s (%s)",
    LR_DETAIL_WON_ONLY = "획득: %s",
    LR_PEOPLE = "%d명",
    LR_IN_COMBAT = "전투가 끝난 뒤에 공지해 주세요.",
    LR_NO_RESULT = "아직 공지할 결과가 없습니다.",
    LR_TIP_HEAD = "입찰/차비/포기",
    LR_TIP_CHAT_ONLY = "일부 선택만 받았습니다",
    LR_REAL_READ = "실제 입찰/차비 줄도 읽었습니다: %s",
    LR_HISTORY_READ = "전리품 기록도 읽었습니다: %s %s",
    LR_TEST_RESULT = "입찰/차비 줄 읽기: %d개 중 %d개",
    LR_TEST_API_YES = "전리품 기록: 있음 (다른 사람 선택·숫자도 읽음)",
    LR_TEST_API_NO = "전리품 기록: 없음 (채팅 줄로만 읽음)",
    LR_TEST_NO_ITEM = "전리품 주사위 창을 시험할 템이 없습니다.",
    LR_TEST_BOSS = "시험용 넴드",
    LR_POSITION_RESET = "전리품 주사위 창과 결과 알림을 처음 자리로 옮겼습니다.",
    LR_TOAST_TIP_CLICK = "클릭: 전리품 주사위 창에서 보기",
    LR_TOAST_TIP_RIGHT = "오른쪽 클릭: 닫기  ·  끌기: 알림 자리 옮기기",
    HELP_LOOT_ROLLS = "전리품 주사위 창 열기",
    SETTINGS_LR_NAME = "전리품 주사위",
    SETTINGS_LR_ABOUT = "게임의 주사위 창에서 누가 입찰·차비·포기를\n눌렀는지와 주사위 숫자를 보여 줍니다.\n"
        .. "한 넴드에서 함께 나온 템은 한 화면에 같이 보입니다.",
    SETTINGS_LR_POPUP = "전리품 주사위가 시작되면 창 보이기",
    SETTINGS_LR_AUTOCLOSE = "모두 굴린 뒤 창 닫기",
    SETTINGS_LR_AUTOCLOSE_OFF = "끄기",
    SETTINGS_LR_SECONDS = "%d초",
    SETTINGS_LR_AUTOCLOSE_NOTE = "저절로 뜬 창만, 한 보스의 템이 모두 끝나면 닫습니다.\n"
        .. "마우스를 올려 두면 기다립니다.",
    SETTINGS_LR_TOAST = "모두 굴리면 템마다 결과 알림 보이기",
    SETTINGS_LR_TOAST_NOTE = "누가 어떤 템을 무엇(입찰·차비 등)으로 얻었는지 8초 동안 보입니다.\n"
        .. "골팟 화면에서는 띄우지 않습니다.",
    SETTINGS_LR_GROW = "토스트가 늘어나는 방향",
    SETTINGS_LR_GROW_down = "아래로",
    SETTINGS_LR_GROW_up = "위로",
    SETTINGS_LR_GROW_NOTE = "첫 토스트는 그 자리에 있고, 새 토스트가 이 방향으로 이어 붙습니다.\n"
        .. "토스트를 끌면 첫 자리를 옮깁니다.",
    SETTINGS_LR_NOTES = "선택과 숫자는 게임의 전리품 기록과\n"
        .. "채팅의 주사위 줄에서 읽습니다. 게임이 알려 준 만큼만 보입니다.\n"
        .. "본 창에서 템 아이콘에 마우스를 올리면\n"
        .. "그 템을 어떻게 굴렸는지 보입니다.",
    SETTINGS_LR_OPEN = "창 열기",
    SETTINGS_LR_RESET = "창 위치 처음으로",
}
-- LR_TEST_RESULT는 두 언어 모두 (읽은 수, 만든 수) 순서다. 한국어 문장은 "%d개 중 %d개"라서
-- 만든 수가 먼저 읽히도록 값을 바꿔 넣는다(아래 테스트). LR_BLOCK_ROLLING은 두 언어 모두 (고른 수, 전체).
for key, value in pairs(EN) do
    ns.EN[key] = value
end
for key, value in pairs(KO) do
    ns.KO[key] = value
end

local GetItemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

local loose = {}                      -- 기록 밖(던전 밖 그룹 등)에서 본 판
local viewList                        -- 창이 보여 주는 판 목록(끝이 가장 최근)
local viewDrop                        -- 그 목록에서 보는 판(nil이면 가장 최근 판)
local viewTest = false                -- 테스트 기록의 판을 보는 중인지
local linePatterns                    -- 채팅 줄 패턴(처음 쓸 때 만든다)
local frame
local blocks = {}                     -- 창의 템 덩어리(묶음 안 템마다 하나)
local ui = {}
local missingBoss = {}                -- 전리품 기록에 이름을 물어봤지만 없던 넴드 번호(접속마다 한 번만 묻는다)
local RefreshWindow = function() end
local ShowWindow = function() end
local ShowToast = function() end
local autoShown = false               -- 판이 시작돼 창이 저절로 떴는지(그런 창만 저절로 닫는다)
local closeAt                         -- 저절로 닫을 시각(GetTime)
local toasted = setmetatable({}, { __mode = "k" })   -- 토스트를 띄웠거나 띄우지 않기로 한 판(메모리에만)
local toasts = {}                     -- 보이는 토스트 { frame, list, drop, untilAt }, 오래된 것부터
local toastPool = {}
local toastAnchor

-------------------------------------------------------------------------------
-- 판 읽기 도우미
-------------------------------------------------------------------------------
local function ItemID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

local function Stale(drop)
    return not drop.done and time() - drop.at > STALE_SECONDS
end

-- 고른 것의 이름. 끝난 판에서 아직 "고민 중"인 사람은 "선택 안 함"이다.
local function ChoiceText(choice, drop)
    if choice == "wait" and drop and (drop.done or Stale(drop)) then
        return L.LR_CHOICE_none
    end
    return L["LR_CHOICE_" .. (choice or "unknown")] or L.LR_CHOICE_unknown
end

local function Colored(choice, text)
    return "|c" .. (CHOICE_COLOR[choice or "unknown"] or CHOICE_COLOR.unknown) .. text .. "|r"
end

local function ChoiceOfState(state)
    if type(state) ~= "number" then
        return nil
    end
    local enum = Enum and Enum.EncounterLootDropRollState or STATE_DEFAULT
    if state == enum.NeedMainSpec or state == enum.NeedOffSpec then
        return "need"
    elseif state == enum.Transmog then
        return "transmog"
    elseif state == enum.Greed then
        return "greed"
    elseif state == enum.Pass then
        return "pass"
    elseif state == enum.NoRoll then
        return "wait"
    end
    return nil
end

-- 실제로 주사위를 굴린 판인지: 내 주사위 창이 떴거나, 누군가 입찰·차비·포기를 골랐다.
local function Rolled(drop)
    if drop.rid then
        return true
    end
    for _, player in ipairs(drop.players) do
        if player.choice and player.choice ~= "wait" then
            return true
        end
    end
    return false
end

local function WinnerOf(drop)
    if not drop.winner then
        return nil
    end
    for _, player in ipairs(drop.players) do
        if player.key == drop.winner then
            return player
        end
    end
    return nil
end

-- "입찰 87"처럼 고른 것과 숫자. 둘 다 모르면 빈 글.
local function PlayerDetail(player, drop)
    local parts = {}
    if player.choice and player.choice ~= "wait" then
        table.insert(parts, ChoiceText(player.choice, drop))
    end
    if player.roll then
        table.insert(parts, tostring(player.roll))
    end
    return table.concat(parts, " ")
end

local function ResultText(drop)
    local winner = WinnerOf(drop)
    if winner then
        local detail = PlayerDetail(winner, drop)
        if detail ~= "" then
            return L.LR_RESULT_WINNER:format(winner.name, detail)
        end
        return L.LR_RESULT_WINNER_ONLY:format(winner.name)
    elseif drop.allPassed then
        return L.LR_RESULT_ALL_PASSED
    elseif drop.tied then
        return L.LR_RESULT_TIE
    end
    return L.LR_RESULT_NONE
end

-- 묶음의 판이 모두 끝났는지: 승자, 모두 포기, 또는 결과를 받지 못한 판(Stale). 모의: batch_finished
local function BatchFinished(batch)
    if not batch or #batch == 0 then
        return false
    end
    for _, drop in ipairs(batch) do
        if not (drop.done or Stale(drop)) then
            return false
        end
    end
    return true
end

-- 저절로 닫기: 창이 보이는 동안 1초마다 부른다. 저절로 뜬 창이고 묶음이 모두 끝났으면 delay초 뒤에 닫는다.
-- 마우스를 올려 둔 동안은 기다리고, 뗀 뒤 MOUSE_GRACE초를 더 기다린다. 닫을 때 true. 모의: auto_close_step
local function AutoCloseStep(finished, now, mouseOver, delay)
    if not autoShown or delay <= 0 or not finished then
        closeAt = nil
        return false
    end
    if not closeAt then
        closeAt = now + delay
        return false
    end
    if mouseOver then
        closeAt = math.max(closeAt, now + MOUSE_GRACE)
        return false
    end
    if now >= closeAt then
        closeAt = nil
        return true
    end
    return false
end

-- 토스트를 띄울 판: 설정이 켜져 있고, 골팟 화면이 아니고(창 팝업과 같다), 실제로 굴려서 끝난 판이며,
-- 끝난 지 TOAST_RECENT초 안이다. 한 판에 한 번은 Changed가 toasted로 맞춘다. 모의: should_toast
local function ShouldToast(drop)
    local db = ns.GetDB()
    local session = db.session
    return db.lootRollToast ~= false and not (session and session.mode == "gold") and drop.done == true
        and Rolled(drop) and time() - (drop.doneAt or 0) <= TOAST_RECENT
end

-- 토스트 오른쪽 글: "이름 (입찰 87)"(이름은 직업 색, 고른 것은 창과 같은 색). 고른 것과 숫자를 모르면 이름만,
-- 모두 포기면 "모두 포기", 결과가 없으면 nil. 모의: toast_result
local function ToastResult(drop)
    local winner = WinnerOf(drop)
    if winner then
        local who = ns.ColoredName({ name = winner.name, class = winner.class }, winner.key)
        local detail = PlayerDetail(winner, drop)
        if detail ~= "" then
            return who .. " (" .. Colored(winner.choice, detail) .. ")"
        end
        return who
    elseif drop.allPassed then
        return Colored("pass", L.LR_RESULT_ALL_PASSED)
    end
    return nil
end

-- 승자 먼저, 그다음 고른 것 순서(입찰, 형상변환, 차비, 마력 추출, 포기, 고민 중), 같으면 높은 수.
local function SortedPlayers(drop)
    local list = {}
    for _, player in ipairs(drop.players) do
        table.insert(list, player)
    end
    table.sort(list, function(a, b)
        local aWon, bWon = a.key == drop.winner, b.key == drop.winner
        if aWon ~= bWon then
            return aWon
        end
        local aOrder = CHOICE_ORDER[a.choice or "unknown"] or #CHOICES
        local bOrder = CHOICE_ORDER[b.choice or "unknown"] or #CHOICES
        if aOrder ~= bOrder then
            return aOrder < bOrder
        end
        if (a.roll or -1) ~= (b.roll or -1) then
            return (a.roll or -1) > (b.roll or -1)
        end
        return a.key < b.key
    end)
    return list
end

-- 고른 것마다 사람 목록: { choice, label, names = { "루 87", ... } }.
-- skipWinner: 승자를 뺀다(공지에서 승자는 앞에 따로 쓴다). colored: 승자를 금색으로 칠한다.
local function Groups(drop, skipWinner, colored)
    local groups, byChoice = {}, {}
    for _, player in ipairs(SortedPlayers(drop)) do
        local isWinner = player.key == drop.winner
        if not (skipWinner and isWinner) then
            local choice = player.choice or "unknown"
            local group = byChoice[choice]
            if not group then
                group = { choice = choice, label = ChoiceText(choice, drop), names = {} }
                byChoice[choice] = group
                table.insert(groups, group)
            end
            local text = player.roll and (player.name .. " " .. player.roll) or player.name
            if colored and isWinner then
                text = "|cffffd100" .. text .. "|r"
            end
            table.insert(group.names, text)
        end
    end
    return groups
end

-------------------------------------------------------------------------------
-- 판 모으기
-------------------------------------------------------------------------------
-- 기록 중인 던전이면 그 기록에, 아니면 잠깐 쓰는 목록에 넣는다(LootCount.lua의 Record와 같은 조건).
local function RecordList()
    local session = ns.GetDB().session
    local mapID = ns.InstanceInfo()
    if session and mapID and session.map == mapID and IsInGroup() then
        session.rolls = session.rolls or {}
        return session.rolls
    end
    return loose
end

local function NewDrop(list, id, link)
    local drop = { at = time(), id = id, link = link, players = {} }
    table.insert(list, drop)
    while #list > MAX_DROPS do
        table.remove(list, 1)
    end
    return drop
end

-- 전리품 기록 번호가 같은 판. 번호는 다시 쓰일 수 있어 템 번호와 시간(30분)도 맞춰 본다.
-- 늦게 온 기록이 판을 둘로 만들지 않게 목록 전체(최대 60판)를 본다.
local function FindHid(list, hid, id)
    local now = time()
    for index = #list, 1, -1 do
        local drop = list[index]
        if drop.hid == hid and drop.id == id and now - (drop.doneAt or drop.at) <= HISTORY_KEEP_SECONDS then
            return drop
        end
    end
    return nil
end

-- 아직 안 끝난 같은 템의 판(가장 최근 것). field를 주면 그 칸이 비어 있는 판만 찾는다.
local function FindOpen(list, id, field)
    local now = time()
    for index = #list, 1, -1 do
        local drop = list[index]
        if now - drop.at > MATCH_SECONDS then
            return nil
        end
        if drop.id == id and not drop.done and not (field and drop[field]) then
            return drop
        end
    end
    return nil
end

-- 방금 끝난 같은 템의 판: 채팅 줄과 전리품 기록 중 한쪽이 판이 끝난 뒤에 온 경우.
-- field를 주면 그 칸이 비어 있는 판만 찾는다.
local function FindFinished(list, id, field)
    local now = time()
    for index = #list, math.max(1, #list - 20), -1 do
        local drop = list[index]
        if drop.id == id and drop.done and not (field and drop[field])
            and now - (drop.doneAt or drop.at) <= LATE_SECONDS then
            return drop
        end
    end
    return nil
end

-- 이름과 직업은 지금 기록(테스트 중이면 테스트 기록)의 파티원 정보로 채운다.
local function KnownMember(key)
    local session = ns.GetTestSession() or ns.GetDB().session
    return session and session.members and session.members[key]
end

-- 판의 사람. 이름은 가장 긴 것("만두"보다 "만두 갈비"), 직업은 아는 것을 남긴다.
local function PlayerIn(drop, name, class)
    local key = ns.KeyOf(name)
    if not key then
        return nil
    end
    local player
    for _, other in ipairs(drop.players) do
        if other.key == key then
            player = other
            break
        end
    end
    if not player then
        local member = KnownMember(key)
        player = { key = key, name = member and member.name or key, class = member and member.class or nil }
        table.insert(drop.players, player)
    end
    local short = ns.Short(name)
    if short and #short > #player.name then
        player.name = short
    end
    if type(class) == "string" and class ~= "" then
        player.class = class
    end
    return player
end

-- 고른 것을 "고민 중"으로 되돌리지 않는다(전리품 기록이 채팅보다 늦게 올 수 있다).
local function SetChoice(player, choice)
    if choice and (choice ~= "wait" or not player.choice) then
        player.choice = choice
    end
end

local function Finish(drop, winnerKey)
    if winnerKey then
        drop.winner = winnerKey
    end
    if not drop.done then
        drop.done = true
        drop.doneAt = time()
    end
end

local function SetView(list, drop)
    viewList, viewDrop = list, drop
    local test = ns.GetTestSession()
    viewTest = test ~= nil and list ~= nil and list == test.rolls
end

-- 판이 바뀌면 창을 다시 그린다. 처음으로 누가 골랐거나 내 주사위 창이 뜬 판은 그 판을 보여 주고,
-- 설정에 따라 창을 연다.
local function Changed(list, drop)
    -- 끝난 판은 본 창의 입찰·차비 칸에도 들어가므로 본 창도 다시 그린다.
    if drop.done then
        ns.Refresh()
        -- 템마다 토스트(2026-12-06): 결과가 처음 나온 판에 한 번만 본다(전리품 기록과 채팅 줄 두 길 모두 여기를 지난다).
        if not toasted[drop] then
            toasted[drop] = true
            if ShouldToast(drop) then
                ShowToast(list, drop)
            end
        end
    end
    if not drop.seen and Rolled(drop) then
        drop.seen = true
        SetView(list, drop)
        -- 지금 기록이 골팟 화면(본 창 [골팟])이면 저절로 열지 않는다: 모두 포기하고 공장이 가져가는 판마다 떠서.
        local session = ns.GetDB().session
        local gold = session and session.mode == "gold"
        if ns.GetDB().lootRollPopup ~= false and not gold then
            autoShown = true          -- 저절로 뜬 창: 묶음이 모두 끝나면 저절로 닫는다(AutoCloseStep)
            ShowWindow()
            return
        end
    end
    RefreshWindow()
end

-------------------------------------------------------------------------------
-- 1) 전리품 기록
-------------------------------------------------------------------------------
local function ReadRollInfo(drop, entry)
    if type(entry) ~= "table" then
        return nil
    end
    local name = ns.Plain(entry.playerName)
    if ns.Plain(entry.isSelf) == true then
        name = UnitName("player")
    end
    local player = PlayerIn(drop, name, ns.Plain(entry.playerClass))
    if not player then
        return nil
    end
    SetChoice(player, ChoiceOfState(ns.Plain(entry.state)))
    local roll = ns.Plain(entry.roll)
    if type(roll) == "number" then
        player.roll = roll
    end
    return player
end

-- 전리품 기록의 판 하나(GetSortedInfoForDrop의 결과)를 읽는다. 값마다 숨김 여부를 본다.
-- 승자는 info.winner로만 정한다(굴리는 중의 선두를 승자로 잘못 보지 않게).
-- 돌려주는 값: 판, 이번에 끝났는지.
local function ReadDropInfo(list, hid, info, test)
    if type(info) ~= "table" then
        return nil
    end
    local link = ns.ItemLink(ns.Plain(info.itemHyperlink))
    local id = ItemID(link)
    if not id then
        return nil
    end
    local drop = FindHid(list, hid, id) or FindOpen(list, id, "hid") or FindFinished(list, id, "hid")
    local created = drop == nil
    if created then
        drop = NewDrop(list, id, link)
    end
    local wasDone = drop.done
    drop.hid = hid
    drop.test = test or drop.test
    local infos = ns.Plain(info.rollInfos)
    if type(infos) == "table" then
        for _, entry in ipairs(infos) do
            ReadRollInfo(drop, entry)
        end
    end
    local winner = ReadRollInfo(drop, ns.Plain(info.winner))
    if winner then
        Finish(drop, winner.key)
    end
    if ns.Plain(info.allPassed) == true then
        drop.allPassed = true
        Finish(drop)
    end
    drop.tied = ns.Plain(info.isTied) == true or nil
    if created and drop.done then
        drop.seen = true              -- 처음 본 판이 이미 끝나 있으면(늦게 받은 기록) 창은 띄우지 않는다
        toasted[drop] = true          -- 토스트도 띄우지 않는다(접속·/reload 뒤 지난 판이 한꺼번에 올 수 있다)
    end
    Changed(list, drop)
    return drop, drop.done and not wasDone
end

local function OnHistoryDrop(encounterID, lootListID)
    encounterID, lootListID = ns.Plain(encounterID), ns.Plain(lootListID)
    if type(encounterID) ~= "number" or type(lootListID) ~= "number" then
        return
    end
    local ok, info = pcall(C_LootHistory.GetSortedInfoForDrop, encounterID, lootListID)
    if not ok then
        return
    end
    local drop, finished = ReadDropInfo(RecordList(), encounterID .. ":" .. lootListID, info)
    if drop and finished and ns.GetTestSession() then
        ns.Say(L.LR_HISTORY_READ:format(drop.link or "?", ResultText(drop)))
    end
end

-------------------------------------------------------------------------------
-- 3) 내 주사위 창
-------------------------------------------------------------------------------
local function OnRollStart(rollID)
    rollID = ns.Plain(rollID)
    if type(rollID) ~= "number" or not GetLootRollItemLink then
        return
    end
    local ok, link = pcall(GetLootRollItemLink, rollID)
    link = ok and ns.ItemLink(ns.Plain(link)) or nil
    local id = ItemID(link)
    if not id then
        return
    end
    local list = RecordList()
    local drop = FindOpen(list, id, "rid")
    if not drop then
        drop = NewDrop(list, id, link)
    end
    drop.rid = rollID
    Changed(list, drop)
end

-------------------------------------------------------------------------------
-- 2) 채팅 줄
-------------------------------------------------------------------------------
-- 돌려주는 값: 뜻("choice", "rolled", "won", "allpassed"), 고른 것, 이름, 템 링크, 숫자.
local function ParseLine(text)
    if not linePatterns then
        linePatterns = {}
        for _, spec in ipairs(LINE_FORMATS) do
            local pattern = ns.MakePattern(_G[spec[1]])
            if pattern then
                pattern.spec = spec
                table.insert(linePatterns, pattern)
            end
        end
    end
    for _, pattern in ipairs(linePatterns) do
        local args = ns.Match(pattern, text)
        if args then
            local spec = pattern.spec
            local slots = spec[4]
            local raw = args[slots.link]
            local link = type(raw) == "string" and raw:find("^%s*|[cH]") and ns.ItemLink(raw) or nil
            if link then
                local name
                if spec[5] then
                    name = UnitName("player")
                elseif slots.name then
                    name = args[slots.name]
                    -- 남의 줄 꼴로 나를 "당신"이라고 부르는 경우(LootCount.lua의 ParseLoot와 같은 처리)
                    if type(name) == "string" and YOU and name:lower() == YOU:lower() then
                        name = UnitName("player")
                    end
                end
                local roll = slots.roll and tonumber(args[slots.roll]) or nil
                return spec[2], spec[3], name, link, roll
            end
        end
    end
    return nil
end

-- 테스트 중 실제 줄을 읽었을 때 알리는 짧은 글: "루 입찰 87 획득 [템]".
local function Describe(what, choice, name, roll, link)
    local parts = {}
    local short = ns.Short(name)
    if short then
        table.insert(parts, short)
    end
    if what == "allpassed" then
        table.insert(parts, L.LR_RESULT_ALL_PASSED)
    elseif choice then
        table.insert(parts, ChoiceText(choice))
    end
    if roll then
        table.insert(parts, tostring(roll))
    end
    if what == "won" then
        table.insert(parts, L.LR_WON)
    end
    table.insert(parts, link)
    return table.concat(parts, " ")
end

-- 채팅 줄 하나를 판에 넣는다. 주사위 줄이면 true. list가 없으면 지금 기록(또는 기록 밖 목록).
local function ReadLine(list, text, test)
    local what, choice, name, link, roll = ParseLine(text)
    local id = ItemID(link)
    if not (what and id) then
        return false
    end
    list = list or RecordList()
    local drop = FindOpen(list, id) or FindFinished(list, id)
    if not drop then
        drop = NewDrop(list, id, link)
    end
    drop.test = test or drop.test
    if what == "allpassed" then
        drop.allPassed = true
        Finish(drop)
    else
        local player = PlayerIn(drop, name)
        if player then
            SetChoice(player, choice)
            if roll then
                player.roll = roll
            end
            if what == "won" then
                Finish(drop, player.key)
            end
        end
    end
    if not test and ns.GetTestSession() then
        ns.Say(L.LR_REAL_READ:format(Describe(what, choice, name, roll, link)))
    end
    Changed(list, drop)
    return true
end

-------------------------------------------------------------------------------
-- 묶음과 넴드 이름
-------------------------------------------------------------------------------
-- 같이 굴린 판 묶음: 앞 판과 GROUP_SECONDS 안에 시작된 판은 같은 묶음이다. 한 넴드의 템은 같은 초에,
-- 함께 잡은 두 넴드의 템은 몇 초 차이로 시작된다(2026-11-22 저장 기록: 115판 중 37판이 2~3개씩 묶였다).
-- shown은 시간 순으로 놓인 굴린 판 목록(Current). 돌려주는 값: 묶음 목록, 판 → 묶음 번호 표.
local function Batches(shown)
    local batches, which = {}, {}
    local last
    for _, drop in ipairs(shown) do
        if not (last and drop.at - last.at <= GROUP_SECONDS) then
            table.insert(batches, {})
        end
        table.insert(batches[#batches], drop)
        which[drop] = #batches
        last = drop
    end
    return batches, which
end

-- 넴드 번호 → 이름. 넴드를 잡으면 오는 ENCOUNTER_END·BOSS_KILL의 (번호, 이름)을 적어 둔다.
-- 전리품 기록에서 읽은 판의 번호(hid)는 "넴드 번호:판 번호"이고 일반 몹 템은 넴드 번호가 0이라,
-- 그 넴드를 한 번 잡은 뒤에는 지난 기록의 판에도 이름이 붙는다.
local function BossNames()
    local db = ns.GetDB()
    db.bossNames = db.bossNames or {}
    return db.bossNames
end

local function NoteBoss(encounterID, name)
    encounterID, name = ns.Plain(encounterID), ns.Plain(name)
    if type(encounterID) == "number" and encounterID > 0 and type(name) == "string" and name ~= "" then
        BossNames()[encounterID] = name
    end
end

-- 판의 넴드 이름. 적어 둔 이름이 없으면 게임의 전리품 기록에 한 번 물어본다(이 클라이언트에 없을 수 있다).
local function BossName(drop)
    if drop.boss then
        return drop.boss                  -- 테스트 판
    end
    local encounterID = type(drop.hid) == "string" and tonumber(drop.hid:match("^(%d+):")) or nil
    if not encounterID or encounterID == 0 then
        return nil
    end
    local names = BossNames()
    if not names[encounterID] and not missingBoss[encounterID] then
        missingBoss[encounterID] = true
        if C_LootHistory and C_LootHistory.GetInfoForEncounter then
            local ok, info = pcall(C_LootHistory.GetInfoForEncounter, encounterID)
            info = ok and ns.Plain(info) or nil
            if type(info) == "table" then
                NoteBoss(encounterID, info.encounterName)
            end
        end
    end
    return names[encounterID]
end

-- 묶음의 넴드 이름(여럿이면 ", "로 잇는다). 일반 몹 템뿐이거나 이름을 모르면 nil.
local function BatchBoss(batch)
    local names, seen = {}, {}
    for _, drop in ipairs(batch) do
        local name = BossName(drop)
        if name and not seen[name] then
            seen[name] = true
            table.insert(names, name)
        end
    end
    return #names > 0 and table.concat(names, ", ") or nil
end

local events = CreateFrame("Frame")
events:RegisterEvent("CHAT_MSG_LOOT")
events:RegisterEvent("START_LOOT_ROLL")
if C_LootHistory and C_LootHistory.GetSortedInfoForDrop then
    pcall(events.RegisterEvent, events, "LOOT_HISTORY_UPDATE_DROP")
end
-- 넴드를 잡으면 ENCOUNTER_END(번호, 이름, 난이도, 인원, 성공)와 BOSS_KILL(번호, 이름)이 온다(NoteBoss).
for _, event in ipairs({ "ENCOUNTER_END", "BOSS_KILL" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, ...)
    if not ns.GetDB() then
        return
    end
    if event == "CHAT_MSG_LOOT" then
        local text = ns.Plain((...))
        if type(text) == "string" then
            ReadLine(nil, text)
        end
    elseif event == "START_LOOT_ROLL" then
        OnRollStart((...))
    elseif event == "LOOT_HISTORY_UPDATE_DROP" then
        OnHistoryDrop(...)
    elseif event == "ENCOUNTER_END" or event == "BOSS_KILL" then
        NoteBoss(...)
    end
end)

-------------------------------------------------------------------------------
-- 창
-------------------------------------------------------------------------------
local function SavePosition()
    local left, top = frame:GetLeft(), frame:GetTop()
    if not (left and top) then
        return
    end
    ns.GetDB().lootRollPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, top)
    frame:SetUserPlaced(false)
end

local function PlaceFrame()
    local position = ns.GetDB().lootRollPosition or DEFAULT_POSITION
    frame:ClearAllPoints()
    frame:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

-- 창에 보일 판(실제로 굴린 판)과 그중 지금 보는 판의 번호.
local function Current()
    local shown = {}
    for _, drop in ipairs(viewList or {}) do
        if Rolled(drop) then
            table.insert(shown, drop)
        end
    end
    local pos = #shown
    for index, drop in ipairs(shown) do
        if drop == viewDrop then
            pos = index
            break
        end
    end
    return shown[pos], pos, #shown, shown
end

-- 굴린 템 목록의 한 줄: "00:21  ·  [템]  ·  루 획득 (입찰 87)"
local function DropLabel(drop)
    local _, _, _, _, icon = GetItemInfoInstant(drop.id)
    local item = drop.link and drop.link:gsub("|H.-|h(.-)|h", "%1") or ("item:" .. drop.id)
    local outcome
    local winner = WinnerOf(drop)
    if winner then
        local who = ns.ColoredName({ name = winner.name, class = winner.class }, winner.key)
        local detail = PlayerDetail(winner, drop)
        outcome = detail ~= "" and L.LR_PICK_WON:format(who, detail) or L.LR_PICK_WON_ONLY:format(who)
    elseif drop.allPassed then
        outcome = L.LR_RESULT_ALL_PASSED
    elseif drop.tied then
        outcome = L.LR_PICK_TIE
    elseif drop.done then
        outcome = L.LR_PICK_DONE
    elseif Stale(drop) then
        outcome = L.LR_PICK_STALE
    else
        outcome = L.LR_PICK_ROLLING
    end
    return date("%H:%M", drop.at) .. "  ·  |T" .. (icon or QUESTION_ICON) .. ":14:14|t " .. item .. "  ·  " .. outcome
end

-- 창에 보일 묶음: 지금 보는 판이 든 묶음. 돌려주는 값: 묶음, 몇 번째 묶음, 묶음 수, 묶음 목록.
local function CurrentBatch()
    local drop, _, _, shown = Current()
    local batches, which = Batches(shown)
    if not drop then
        return nil, 0, 0, batches
    end
    local pos = which[drop]
    return batches[pos], pos, #batches, batches
end

-- 굴린 템 목록의 한 줄. 템이 하나면 DropLabel, 여럿이면 "18:39  ·  테라드라스 공주  ·  [아이콘들] 템 3개".
-- 넴드 이름을 모르면 첫 템 이름을 쓴다("[화염석 손칼] 외 2개"). 아직 굴리는 템이 있으면 끝에 쓴다.
local function BatchLabel(batch)
    if #batch == 1 then
        return DropLabel(batch[1])
    end
    local icons, rolling = {}, false
    for _, drop in ipairs(batch) do
        local _, _, _, _, icon = GetItemInfoInstant(drop.id)
        table.insert(icons, "|T" .. (icon or QUESTION_ICON) .. ":14:14|t")
        rolling = rolling or not (drop.done or Stale(drop))
    end
    local first, boss = batch[1], BatchBoss(batch)
    local what
    if boss then
        what = boss .. "  ·  " .. table.concat(icons) .. " " .. L.LR_PICK_ITEMS:format(#batch)
    else
        local item = first.link and first.link:gsub("|H.-|h(.-)|h", "%1") or ("item:" .. first.id)
        what = table.concat(icons) .. " " .. L.LR_PICK_MORE:format(item, #batch - 1)
    end
    return date("%H:%M", first.at) .. "  ·  " .. what .. (rolling and ("  ·  " .. L.LR_PICK_ROLLING) or "")
end

-- 본 창의 기록 목록처럼 지금 목록의 묶음을 최근 것부터 띄운다. 고르면 그 묶음을 보여 준다.
local function OpenDropMenu(owner)
    local _, _, count, batches = CurrentBatch()
    if count == 0 or not (MenuUtil and MenuUtil.CreateContextMenu) then
        return
    end
    MenuUtil.CreateContextMenu(owner, function(_, root)
        root:CreateTitle(L.LR_PICK_TITLE)
        if count > MENU_ROWS and root.SetScrollMode then
            root:SetScrollMode(MENU_ROWS * 20)
        end
        for index = count, 1, -1 do
            local batch = batches[index]
            root:CreateRadio(BatchLabel(batch), function()
                local _, pos = CurrentBatch()
                return pos == index
            end, function()
                viewDrop = batch[#batch]
                autoShown = false             -- 다른 묶음을 골라 보는 중: 저절로 닫지 않는다
                RefreshWindow()
                return MenuResponse and MenuResponse.Close
            end)
        end
    end)
end

-- 공지 첫 줄: 템만("[흑석 반지]"). 누가 가져갔는지는 다음 줄(고른 것별, 가져간 사람이 맨 앞)이 보여
-- 준다. 아직 승자가 없으면 상태를 붙인다("[템] · 굴리는 중 (2/4명 선택)"). 2026-11-23 사용자 요청으로
-- 주사위 창과 같게 바꿨다. 예전 첫 줄("[전리품 주사위] [템] 별 하늘 획득 (입찰 97)")은 다음 줄과 겹쳤다.
local function HeadLine(drop)
    local link = drop.link or "?"
    if WinnerOf(drop) then
        return link
    elseif drop.allPassed then
        return L.LR_LINE_ALL_PASSED:format(link)
    elseif drop.tied then
        return L.LR_LINE_TIE:format(link)
    elseif Stale(drop) then
        return L.LR_LINE_STALE:format(link)
    elseif drop.hid then
        local chosen = 0
        for _, player in ipairs(drop.players) do
            if player.choice and player.choice ~= "wait" then
                chosen = chosen + 1
            end
        end
        return L.LR_LINE_ROLLING:format(link, chosen, #drop.players)
    end
    return L.LR_LINE_ROLLING_CHAT:format(link)
end

-- 공지에서 첫 줄 다음 줄들: 고른 것마다 한 줄, 이름은 쉼표로 잇는다("차비: Arden 83, 별 26, 나무 20").
-- 첫 줄에 승자를 쓰지 않으므로 가져간 사람의 무리를 맨 앞에, 그 사람을 무리 맨 앞에 둔다(SortedPlayers:
-- 승자, 고른 것 순서, 높은 수 순). 2026-11-23 전에는 숫자 순위를 " > "로 이었다.
-- 숫자 없는 무리가 6명 이상이면 "포기 7명"처럼 수만 쓴다. 이름은 짧은 이름(첫 낱말)이다.
local function DetailParts(drop)
    local byChoice, order = {}, {}
    for _, player in ipairs(SortedPlayers(drop)) do
        local choice = player.choice or "unknown"
        if not byChoice[choice] then
            byChoice[choice] = {}
            table.insert(order, choice)
        end
        table.insert(byChoice[choice], player)
    end
    local parts = {}
    for _, choice in ipairs(order) do
        local players = byChoice[choice]
        local label = ChoiceText(choice, drop)
        local rolled = true
        for _, player in ipairs(players) do
            if not player.roll then
                rolled = false
            end
        end
        local pieces = {}
        if rolled then
            for _, player in ipairs(players) do
                table.insert(pieces, player.key .. " " .. player.roll)
            end
            ns.PackGroup(label .. ": ", pieces, ", ", parts)
        elseif #players > 5 then
            table.insert(parts, label .. " " .. L.LR_PEOPLE:format(#players))
        else
            for _, player in ipairs(players) do
                table.insert(pieces, player.roll and (player.key .. " " .. player.roll) or player.key)
            end
            ns.PackGroup(label .. ": ", pieces, ", ", parts)
        end
    end
    return parts
end

-- 한 템의 공지 줄을 lines에 더한다: 템 한 줄, 그다음 고른 것마다 한 줄("입찰: Arden 85, 고구마칩 3",
-- "포기: 고구마칩"). 승자만 아는 판(채팅의 승자 줄만 읽음)은 첫 줄에 승자가 없으니 "획득: 별 (입찰 97)"
-- 한 줄을 붙인다. 아직 아무것도 모르는 판이면 false.
local function AddAnnounceLines(drop, lines)
    if #drop.players == 0 and not drop.allPassed then
        return false
    end
    table.insert(lines, HeadLine(drop))
    local winner = WinnerOf(drop)
    if #drop.players > 1 then
        for _, part in ipairs(DetailParts(drop)) do
            table.insert(lines, part)
        end
    elseif winner then
        local detail = PlayerDetail(winner, drop)
        table.insert(lines, detail ~= "" and L.LR_DETAIL_WON:format(winner.key, detail)
            or L.LR_DETAIL_WON_ONLY:format(winner.key))
    end
    return true
end

-- drops의 결과를 파티·공격대 채팅에 올린다. 아래의 결과 공지 단추는 보이는 묶음 전부를, 템 줄의
-- [공지]는 그 템 하나를 넘긴다.
local function Announce(drops)
    if InCombatLockdown() then
        ns.Say(L.LR_IN_COMBAT)
        return
    end
    local lines, test = {}, false
    for _, drop in ipairs(drops) do
        if AddAnnounceLines(drop, lines) then
            test = test or drop.test == true
        end
    end
    if #lines == 0 then
        ns.Say(L.LR_NO_RESULT)
        return
    end
    ns.SendLines(lines, test)
end

local function AnnounceBatch()
    local batch = CurrentBatch()
    if batch then
        Announce(batch)
    end
end

-- 템 덩어리 첫 줄 오른쪽의 결과: "Arden 입찰 85", "모두 포기", "굴리는 중 2/4" 등.
local function BlockResult(drop)
    local winner = WinnerOf(drop)
    if winner then
        local name = ns.ColoredName({ name = winner.key, class = winner.class }, winner.key)
        local detail = PlayerDetail(winner, drop)
        return detail ~= "" and (name .. " " .. Colored(winner.choice, detail)) or name
    elseif drop.allPassed then
        return Colored("pass", L.LR_RESULT_ALL_PASSED)
    elseif drop.tied then
        return L.LR_PICK_TIE
    elseif drop.done then
        return L.LR_PICK_DONE
    elseif Stale(drop) then
        return Colored("wait", L.LR_PICK_STALE)
    elseif drop.hid then
        local chosen = 0
        for _, player in ipairs(drop.players) do
            if player.choice and player.choice ~= "wait" then
                chosen = chosen + 1
            end
        end
        return L.LR_BLOCK_ROLLING:format(chosen, #drop.players)
    end
    return L.LR_PICK_ROLLING
end

-- 템 덩어리의 둘째 줄부터: 고른 것마다 한 줄, 이름(직업 색, 첫 낱말)과 숫자.
-- "입찰  Arden 85" / "차비  Jiho, 별" / "포기  고구마칩". 숫자 없는 사람이 6명 이상인 무리는
-- "포기  7명"처럼 수만 쓴다(DetailParts와 같은 규칙).
local function ChoiceLines(drop)
    local byChoice, order = {}, {}
    for _, player in ipairs(SortedPlayers(drop)) do
        local choice = player.choice or "unknown"
        if not byChoice[choice] then
            byChoice[choice] = {}
            table.insert(order, choice)
        end
        table.insert(byChoice[choice], player)
    end
    local parts = {}
    for _, choice in ipairs(order) do
        local players = byChoice[choice]
        local label = Colored(choice, ChoiceText(choice, drop))
        local rolled = false
        for _, player in ipairs(players) do
            rolled = rolled or player.roll ~= nil
        end
        if #players > 5 and not rolled then
            table.insert(parts, label .. "  " .. L.LR_PEOPLE:format(#players))
        else
            local names = {}
            for _, player in ipairs(players) do
                local name = ns.ColoredName({ name = player.key, class = player.class }, player.key)
                table.insert(names, player.roll and (name .. " " .. player.roll) or name)
            end
            table.insert(parts, label .. "  " .. table.concat(names, ", "))
        end
    end
    if #parts == 0 then
        return L.LR_NO_PLAYERS
    end
    return table.concat(parts, "\n")
end

-- 묶음 안 템 하나의 덩어리. 첫 줄은 아이콘·템·결과(마우스를 올리면 템 툴팁, Shift+클릭하면 채팅에
-- 링크, 끌면 창이 움직인다)와 오른쪽 끝의 [공지], 그 아래는 고른 것마다 한 줄(ChoiceLines, 길면 줄을 바꾼다).
local function NewBlock()
    local block = CreateFrame("Frame", nil, frame)
    block.announce = ns.NewButton(block, L.LR_ANNOUNCE_ONE, 34, function()
        if block.drop then
            Announce({ block.drop })
        end
    end, { L.LR_ANNOUNCE_ONE_TITLE, L.LR_ANNOUNCE_ONE_TIP, L.LR_ANNOUNCE_ONE_TIP2 })
    block.announce:SetPoint("TOPRIGHT", block, "TOPRIGHT", 0, 0)
    block.item = CreateFrame("Button", nil, block)
    block.item:SetPoint("TOPLEFT", block, "TOPLEFT", 0, 0)
    block.item:SetPoint("TOPRIGHT", block.announce, "TOPLEFT", -4, 0)
    block.item:SetHeight(ITEM_LINE)
    block.item:RegisterForDrag("LeftButton")
    local highlight = block.item:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints()
    highlight:SetColorTexture(1, 1, 1, 0.08)
    block.icon = block.item:CreateTexture(nil, "ARTWORK")
    block.icon:SetSize(16, 16)
    block.icon:SetPoint("LEFT", block.item, "LEFT", 2, 0)
    block.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    block.result = ns.NewText(block.item, 12)
    block.result:SetPoint("RIGHT", block.item, "RIGHT", -2, 0)
    block.name = ns.NewText(block.item, 12)
    block.name:SetPoint("LEFT", block.icon, "RIGHT", 5, 0)
    block.name:SetPoint("RIGHT", block.result, "LEFT", -8, 0)
    block.choices = ns.NewText(block, 11, 0.85, 0.85, 0.85)
    block.choices:SetPoint("TOPLEFT", block.item, "BOTTOMLEFT", 23, -2)
    block.choices:SetWidth(WIDTH - 16 - 25)    -- 높이를 바로 잴 수 있게 폭을 정해 둔다(FillBlock)
    block.choices:SetWordWrap(true)
    block.choices:SetSpacing(2)
    block.item:SetScript("OnEnter", function(self)
        local drop = block.drop
        if not drop then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        local hyperlink = drop.link and drop.link:match("|H(item:[^|]+)|h")
        if hyperlink then
            GameTooltip:SetHyperlink(hyperlink)
        else
            GameTooltip:SetText(drop.link or ("item:" .. drop.id), 1, 1, 1)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.LR_PICK_SHIFT, 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    block.item:SetScript("OnLeave", ns.HideTooltip)
    block.item:SetScript("OnClick", function()
        local drop = block.drop
        if drop and drop.link and IsModifiedClick("CHATLINK") then
            ns.InsertLink(drop.link)
        end
    end)
    block.item:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    block.item:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)
    return block
end

-- 덩어리를 채우고 높이를 돌려준다.
local function FillBlock(block, drop)
    block.drop = drop
    local _, _, _, _, icon = GetItemInfoInstant(drop.id)
    block.icon:SetTexture(icon or QUESTION_ICON)
    block.name:SetText(drop.link or ("item:" .. drop.id))
    block.result:SetText(BlockResult(drop))
    block.choices:SetText(ChoiceLines(drop))
    return ITEM_LINE + 2 + math.ceil(block.choices:GetStringHeight())
end

local function CreateWindow()
    frame = CreateFrame("Frame", "LootCountLootRollFrame", UIParent)
    frame:SetSize(WIDTH, HEADER + 52 + FOOTER)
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
    table.insert(UISpecialFrames, "LootCountLootRollFrame")   -- ESC로 닫기
    ns.Decorate(frame)
    ns.Divider(frame, -HEADER + 3)

    ui.title = ns.NewText(frame, 14, 1, 0.82, 0)
    ui.title:SetPoint("TOPLEFT", frame, "TOPLEFT", 10, -8)
    ui.title:SetText(L.LR_TITLE)
    ui.title:SetWidth(WIDTH - 44)             -- 넴드 이름이 길면 줄인다(X 단추 앞까지)
    ui.close = ns.NewButton(frame, "X", 20, function()
        frame:Hide()
    end, { L.LR_CLOSE })
    ui.close:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, -6)

    -- 묶음 줄: 누르면 본 창의 기록 목록처럼 굴린 템 목록(묶음마다 한 줄)이 뜬다. 끌면 창이 움직인다.
    -- "18:39  ·  템 3개"처럼 쓰고, 오른쪽 끝에 몇 번째 묶음인지 쓴다.
    ui.item = CreateFrame("Button", nil, frame)
    ui.item:SetPoint("TOPLEFT", frame, "TOPLEFT", 6, -26)
    ui.item:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -6, -26)
    ui.item:SetHeight(18)
    ui.item:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    ui.item:RegisterForDrag("LeftButton")
    ui.arrow = ui.item:CreateTexture(nil, "ARTWORK")
    ui.arrow:SetSize(13, 9)
    ui.arrow:SetPoint("LEFT", ui.item, "LEFT", 3, 0)
    ui.arrow:SetAtlas("UI-HUD-ActionBar-PageDownArrow-Up")    -- 본 창의 기록 목록과 같은 아틀라스
    local pickHighlight = ui.item:CreateTexture(nil, "HIGHLIGHT")
    pickHighlight:SetAllPoints()
    pickHighlight:SetColorTexture(1, 1, 1, 0.08)
    ui.count = ns.NewText(ui.item, 11, 0.8, 0.8, 0.8)
    ui.count:SetPoint("RIGHT", ui.item, "RIGHT", -4, 0)
    ui.count:SetWidth(40)
    ui.count:SetJustifyH("RIGHT")
    ui.itemText = ns.NewText(ui.item, 12)
    ui.itemText:SetPoint("LEFT", ui.arrow, "RIGHT", 6, 0)
    ui.itemText:SetPoint("RIGHT", ui.count, "LEFT", -4, 0)
    ui.item:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMLEFT")
        GameTooltip:SetText(L.LR_PICK_TITLE, 1, 0.82, 0)
        GameTooltip:AddLine(L.LR_PICK_CLICK, 0.6, 0.6, 0.6)
        GameTooltip:Show()
    end)
    ui.item:SetScript("OnLeave", ns.HideTooltip)
    ui.item:SetScript("OnClick", function(self)
        ns.HideTooltip()
        OpenDropMenu(self)
    end)
    ui.item:SetScript("OnDragStart", function()
        frame:StartMoving()
    end)
    ui.item:SetScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        SavePosition()
    end)

    ui.empty = ns.NewText(frame, 12, 0.7, 0.7, 0.7)
    ui.empty:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -HEADER - 4)
    ui.empty:SetWidth(WIDTH - 24)
    ui.empty:SetWordWrap(true)
    ui.empty:SetSpacing(2)

    -- 아래 줄: 어디서 읽었는지(넘쳐서 못 그린 템 수도 여기에)와 결과 공지 단추.
    ui.note = ns.NewText(frame, 10, 0.55, 0.55, 0.55)
    ui.note:SetPoint("BOTTOMLEFT", frame, "BOTTOMLEFT", 10, 14)
    ui.note:SetWidth(WIDTH - 100)
    ui.announce = ns.NewButton(frame, L.LR_ANNOUNCE, 72, AnnounceBatch,
        { L.LR_ANNOUNCE, L.LR_ANNOUNCE_TIP, L.LR_ANNOUNCE_TIP2, L.LR_ANNOUNCE_TIP3 })
    ui.announce:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -8, 8)

    -- 굴리는 중 표시와 "결과를 받지 못함"을 맞추려고 보이는 동안 1초마다 다시 그린다. 그때 저절로 닫을지도 본다.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(self, delta)
        elapsed = elapsed + delta
        if elapsed >= 1 then
            elapsed = 0
            RefreshWindow()
            local delay = ns.GetDB().lootRollAutoClose or AUTO_CLOSE_DEFAULT
            if AutoCloseStep(BatchFinished((CurrentBatch())), GetTime(), self:IsMouseOver(), delay) then
                self:Hide()
            end
        end
    end)
    frame:SetScript("OnShow", function()
        RefreshWindow()
    end)
    frame:SetScript("OnHide", function()
        autoShown, closeAt = false, nil
    end)
    if ns.DockRegister then
        ns.DockRegister("lootRolls", frame, 3, PlaceFrame, false, L.LR_TITLE)   -- 본 창 오른쪽에 붙는다(Dock.lua)
    end
end

-- 가장 최근 판이 있는 목록: 테스트 중이면 테스트 기록, 아니면 지금 기록과 기록 밖 목록 중 최근 것.
local function NewestList()
    local test = ns.GetTestSession()
    if test and test.rolls then
        return test.rolls
    end
    local session = ns.GetDB().session
    local saved = session and session.rolls
    local last, other = saved and saved[#saved], loose[#loose]
    if not saved or (other and (not last or other.at > last.at)) then
        return loose
    end
    return saved
end

RefreshWindow = function()
    if not (frame and frame:IsShown()) then
        return
    end
    if viewTest and not ns.GetTestSession() then
        SetView(NewestList())          -- 테스트가 끝나면 실제 판으로 돌아간다
    end
    local batch, pos, count = CurrentBatch()
    -- 묶음이 둘 이상이면 몇 번째 묶음인지 쓴다. 묶음이 없으면 묶음 줄이 마우스를 받지 않아
    -- 그 자리를 끌어도 창이 움직인다.
    ui.count:SetText(count > 1 and (pos .. "/" .. count) or "")
    ui.arrow:SetShown(count > 0)
    ui.item:EnableMouse(count > 0)
    local boss = batch and BatchBoss(batch)
    ui.title:SetText(boss and (L.LR_TITLE .. "  ·  " .. boss) or L.LR_TITLE)
    if not batch then
        ui.itemText:SetText("")
        ui.empty:SetText(L.LR_EMPTY)
        ui.empty:Show()
        for _, block in ipairs(blocks) do
            block:Hide()
            block.drop = nil
        end
        ui.note:SetText("")
        ui.announce:Hide()
        frame:SetHeight(HEADER + 52 + FOOTER)
        return
    end
    ui.empty:Hide()
    ui.itemText:SetText(date("%H:%M", batch[1].at) .. "  ·  "
        .. (#batch == 1 and L.LR_PICK_ONE or L.LR_PICK_ITEMS:format(#batch)))
    -- 템마다 덩어리 하나를 위에서부터 쌓는다. 너무 많으면 MAX_BLOCKS개까지 그리고 나머지는 수만 쓴다.
    local drawn = math.min(#batch, MAX_BLOCKS)
    local y = -HEADER - 2
    for index = 1, math.max(drawn, #blocks) do
        local block = blocks[index]
        if index <= drawn then
            if not block then
                block = NewBlock()
                blocks[index] = block
            end
            block:ClearAllPoints()
            block:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, y)
            block:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -8, y)
            local height = FillBlock(block, batch[index])
            block:SetHeight(height)
            block:Show()
            y = y - height - BLOCK_GAP
        elseif block then
            block:Hide()
            block.drop = nil
        end
    end
    -- 아래 줄: 어디서 읽었는지. 묶음의 판이 전리품 기록과 채팅 줄에서 섞여 왔으면 둘 다 쓴다.
    local history, chat, test = false, false, false
    for _, drop in ipairs(batch) do
        if drop.hid then
            history = true
        else
            chat = true
        end
        test = test or drop.test == true
    end
    local source = history and chat and "MIXED" or history and "HISTORY" or "CHAT"
    local note = L[(test and "LR_SOURCE_TEST_" or "LR_SOURCE_") .. source]
    if #batch > drawn then
        note = L.LR_MORE_ITEMS:format(#batch - drawn) .. "  ·  " .. note
    end
    ui.note:SetText(note)
    ui.announce:Show()
    frame:SetHeight(-y - BLOCK_GAP + 6 + FOOTER)
end

ShowWindow = function()
    if not frame then
        CreateWindow()
    end
    if not viewList then
        SetView(NewestList())
    end
    frame:Show()
    RefreshWindow()
end

-- 사용자가 연 창(명령어, 본 창 메뉴, 설정): 저절로 닫지 않는다.
local function OpenNewest()
    SetView(NewestList())
    autoShown = false
    ShowWindow()
end

-------------------------------------------------------------------------------
-- 템마다 토스트(2026-12-06): 판 하나의 결과가 나오면 "[템]  이름 (입찰 87)"을 한 장 띄운다. 첫 자리에 가장
-- 오래된 장, 새 장은 설정한 방향(db.lootToastGrow: 아래로·위로)으로 이어 붙는다(사용자 요청: 여러 템이 연달아
-- 나올 때 늘어나는 방향을 고르게). MAX_TOASTS장까지, 각 장은 TOAST_SECONDS초 뒤 흐려지며 사라진다(올려 두면
-- 멈춤). 누르면 창에서 그 판을 보여 주고, 오른쪽 클릭하면 닫히고, 끌면 첫 자리를 옮긴다.
-- 모의: visible_toasts, toast_offset, toast_alpha
-------------------------------------------------------------------------------
local function PlaceToastAnchor()
    local position = ns.GetDB().lootToastPosition or TOAST_POSITION
    toastAnchor:ClearAllPoints()
    toastAnchor:SetPoint(position.point, UIParent, position.relPoint, position.x, position.y)
end

local function SaveToastAnchor()
    local left, top = toastAnchor:GetLeft(), toastAnchor:GetTop()
    if not (left and top) then
        return
    end
    ns.GetDB().lootToastPosition = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = left, y = top }
    PlaceToastAnchor()
    toastAnchor:SetUserPlaced(false)
end

-- 놓는 차례 index(1부터, 가장 오래된 장이 1)인 장이 첫 자리에서 떨어진 높이: 위로면 +, 아래로면 -.
local function ToastOffset(index, grow)
    local step = (index - 1) * (TOAST_HEIGHT + TOAST_GAP)
    return grow == "up" and step or -step
end

-- toasts는 오래된 것부터: 첫 자리에 가장 오래된 장, 새 장은 고른 방향으로. 오래된 장이 사라지면 당겨진다.
local function LayoutToasts()
    local grow = ns.GetDB().lootToastGrow
    for index, toast in ipairs(toasts) do
        toast.frame:ClearAllPoints()
        toast.frame:SetPoint("TOP", toastAnchor, "TOP", 0, ToastOffset(index, grow))
    end
end

local function RemoveToast(index)
    local toast = table.remove(toasts, index)
    toast.frame:Hide()
    toast.frame.toast = nil
    table.insert(toastPool, toast.frame)
    LayoutToasts()
end

local function UpdateToasts()
    local now = GetTime()
    for index = #toasts, 1, -1 do
        local toast = toasts[index]
        if toast.frame:IsMouseOver() then
            toast.untilAt = math.max(toast.untilAt, now + 1)
        end
        local left = toast.untilAt - now
        if left <= 0 then
            RemoveToast(index)
        else
            toast.frame:SetAlpha(left >= TOAST_FADE and 1 or left / TOAST_FADE)
        end
    end
    if #toasts == 0 then
        toastAnchor:SetScript("OnUpdate", nil)
    end
end

local function NewToast()
    local toast = CreateFrame("Button", nil, toastAnchor)
    toast:SetSize(TOAST_WIDTH, TOAST_HEIGHT)
    ns.Decorate(toast)
    toast.icon = toast:CreateTexture(nil, "ARTWORK")
    toast.icon:SetSize(20, 20)
    toast.icon:SetPoint("LEFT", toast, "LEFT", 6, 0)
    toast.icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    toast.item = ns.NewText(toast, 12)
    toast.item:SetPoint("LEFT", toast.icon, "RIGHT", 6, 0)
    toast.item:SetWidth(TOAST_ITEM_W)
    toast.result = ns.NewText(toast, 12)
    toast.result:SetJustifyH("RIGHT")
    toast.result:SetPoint("RIGHT", toast, "RIGHT", -8, 0)
    toast.result:SetWidth(TOAST_WIDTH - 6 - 20 - 6 - TOAST_ITEM_W - 6 - 8)
    toast:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    toast:RegisterForDrag("LeftButton")
    toast:SetScript("OnDragStart", function()
        toastAnchor:StartMoving()
    end)
    toast:SetScript("OnDragStop", function()
        toastAnchor:StopMovingOrSizing()
        SaveToastAnchor()
    end)
    toast:SetScript("OnClick", function(self, button)
        local entry = self.toast
        if not entry then
            return
        end
        ns.HideTooltip()
        if button == "RightButton" then
            for index, value in ipairs(toasts) do
                if value == entry then
                    RemoveToast(index)
                    break
                end
            end
            return
        end
        SetView(entry.list, entry.drop)
        autoShown = false             -- 토스트를 눌러 연 창은 사용자가 연 창이다
        ShowWindow()
    end)
    toast:SetScript("OnEnter", function(self)
        local entry = self.toast
        local hyperlink = entry and entry.drop.link and entry.drop.link:match("|H(item:[^|]+)|h")
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        if hyperlink then
            GameTooltip:SetHyperlink(hyperlink)
        else
            GameTooltip:SetText(L.LR_TITLE, 1, 0.82, 0)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(L.LR_TOAST_TIP_CLICK, 0.5, 0.8, 1)
        GameTooltip:AddLine(L.LR_TOAST_TIP_RIGHT, 0.5, 0.8, 1)
        GameTooltip:Show()
    end)
    toast:SetScript("OnLeave", ns.HideTooltip)
    return toast
end

ShowToast = function(list, drop)
    local result = ToastResult(drop)
    if not result then
        return
    end
    if not toastAnchor then
        toastAnchor = CreateFrame("Frame", "LootCountRollToasts", UIParent)
        toastAnchor:SetSize(TOAST_WIDTH, TOAST_HEIGHT)
        toastAnchor:SetFrameStrata("HIGH")
        toastAnchor:SetMovable(true)
        toastAnchor:SetClampedToScreen(true)
        PlaceToastAnchor()
    end
    while #toasts >= MAX_TOASTS do
        RemoveToast(1)                -- 가장 오래된 장부터
    end
    local toast = table.remove(toastPool) or NewToast()
    local _, _, _, _, icon = GetItemInfoInstant(drop.id)
    toast.icon:SetTexture(icon or QUESTION_ICON)
    toast.item:SetText(drop.link or ("item:" .. drop.id))
    toast.result:SetText(result)
    local entry = { frame = toast, list = list, drop = drop, untilAt = GetTime() + TOAST_SECONDS }
    toast.toast = entry
    toast:SetAlpha(1)
    table.insert(toasts, entry)
    LayoutToasts()
    toast:Show()
    toastAnchor:SetScript("OnUpdate", UpdateToasts)
end

-------------------------------------------------------------------------------
-- LootCount.lua와 잇는 곳
-------------------------------------------------------------------------------
ns.ToggleLootRolls = function()
    if frame and frame:IsShown() then
        frame:Hide()
    else
        OpenNewest()
    end
end

-- 본 창의 템과 같은 판: 같은 템의, 시간이 가까운 판. 가져간 사람이 같은 판을 먼저 찾고, 없으면
-- (본 창에서 템을 다른 사람에게 옮긴 경우 등) 같은 템의 가장 최근 판을 쓴다.
local function DropForItem(session, item)
    local list = session and session.rolls
    if not (list and item and item.id) then
        return nil
    end
    local fallback
    for index = #list, 1, -1 do
        local drop = list[index]
        if drop.id == item.id and Rolled(drop)
            and math.abs((drop.doneAt or drop.at) - (item.at or 0)) <= TOOLTIP_SECONDS then
            if drop.winner == item.owner then
                return drop
            end
            fallback = fallback or drop
        end
    end
    return fallback
end

-- 본 창의 템 툴팁(LootCount.lua의 ItemTooltip)에 그 템을 어떻게 굴렸는지 더한다.
-- 본 창의 템을 무엇으로 얻었는지("need", "greed", "transmog", "de"). 그 사람이 이긴 판을 찾지 못하면 nil.
-- LootCount.lua가 얻은 템을 입찰 칸·차비 칸으로 나눌 때 쓴다.
ns.ItemChoice = function(session, item)
    local drop = DropForItem(session, item)
    if not drop or drop.winner ~= item.owner then
        return nil
    end
    local winner = WinnerOf(drop)
    local choice = winner and winner.choice
    if choice == "wait" then
        return nil
    end
    return choice
end

ns.AddRollLines = function(tooltip, session, item)
    local drop = DropForItem(session, item)
    if not drop then
        return
    end
    tooltip:AddLine(" ")
    tooltip:AddLine(L.LR_TIP_HEAD, 1, 0.82, 0)
    for _, group in ipairs(Groups(drop, false, true)) do
        for start = 1, #group.names, NAMES_PER_LINE do
            local last = math.min(start + NAMES_PER_LINE - 1, #group.names)
            local label = start == 1 and (Colored(group.choice, group.label) .. "  ") or "    "
            tooltip:AddLine(label .. table.concat(group.names, ", ", start, last), 0.85, 0.85, 0.85)
        end
    end
    if not drop.hid and #drop.players <= 1 then
        tooltip:AddLine(L.LR_TIP_CHAT_ONLY, 0.55, 0.55, 0.55)
    end
end

-- /득 테스트: 전리품 기록 방식 세 판(끝난 판 둘, 굴리는 중인 판 하나)과 채팅 방식 한 판을 테스트 기록에 넣는다.
-- 채팅 판은 이 클라이언트의 문구로 줄을 만들어 실제 줄과 같은 길로 읽는다.
-- 템과 승자는 LootCount.lua의 테스트 줄과 맞춘다(첫 테스트 파티원이 1번 템, 내가 4번 템을 가져감).
ns.onTest = ns.onTest or {}
table.insert(ns.onTest, function(session, Pick)
    local members = ns.TEST_MEMBERS
    local first = Pick and Pick(1)
    if not (first and members) then
        print("    " .. L.LR_TEST_NO_ITEM)
        return
    end
    local second, third = Pick(2) or first, Pick(4) or first
    session.rolls = {}
    local list = session.rolls
    local me = UnitName("player")
    local _, myClass = UnitClass("player")
    myClass = ns.Plain(myClass)
    local state = Enum and Enum.EncounterLootDropRollState or STATE_DEFAULT
    local function Info(member, rollState, roll, won)
        local name, class = me, myClass
        if member then
            name, class = member.lootName or member.name, member.class
        end
        return {
            playerName = name, playerClass = class, state = rollState, roll = roll,
            isWinner = won == true, isSelf = member == nil,
        }
    end

    -- 첫 테스트 파티원이 입찰 87로 가져간 판: 본 창에서 그 사람의 1번 템 툴팁에도 나온다.
    local winner = Info(members[1], state.NeedMainSpec, 87, true)
    ReadDropInfo(list, "test:1", {
        itemHyperlink = first, allPassed = false, isTied = false, winner = winner,
        rollInfos = {
            winner, Info(nil, state.NeedMainSpec, 45), Info(members[2], state.Greed, 62),
            Info(members[3], state.Pass), Info(members[4], state.Pass),
        },
    }, true)

    -- 채팅 방식: 내가 입찰 72로 가져간 판. 줄마다 누가 무엇을 골랐는지(숫자까지) 맞게 읽었는지 본다.
    -- 문구가 없는 클라이언트면 그 줄은 건너뛴다.
    local cases, broken = {}, {}
    local function Add(key, who, choice, roll, ...)
        local format = _G[key]
        if type(format) == "string" then
            local text = ns.FormatLine(format, ...)
            if text then
                table.insert(cases, { text = text, who = ns.KeyOf(who), choice = choice, roll = roll })
            else
                table.insert(broken, key)
            end
        end
    end
    Add("LOOT_ROLL_NEED_SELF", me, "need", nil, third)
    Add("LOOT_ROLL_GREED", members[2].name, "greed", nil, members[2].name, third)
    Add("LOOT_ROLL_PASSED", members[3].name, "pass", nil, members[3].name, third)
    Add("LOOT_ROLL_ROLLED_NEED", me, "need", 72, 72, third, me)
    if type(_G.LOOT_ROLL_YOU_WON_NO_SPAM_NEED) == "string" then
        Add("LOOT_ROLL_YOU_WON_NO_SPAM_NEED", me, "need", 72, 72, third)
    else
        Add("LOOT_ROLL_YOU_WON", me, nil, nil, third)
    end
    local read, failed = 0, {}
    for _, case in ipairs(cases) do
        local _, choice, name, link, roll = ParseLine(case.text)
        if ItemID(link) == ItemID(third) and ns.KeyOf(name) == case.who
            and choice == case.choice and roll == case.roll then
            ReadLine(list, case.text, true)
            read = read + 1
        else
            table.insert(failed, case.text)
        end
    end

    -- 두 번째 테스트 파티원이 차비 62로 가져간 판: 본 창에서 그 사람의 2번 템이 차비 칸에 나온다.
    local greedWinner = Info(members[2], state.Greed, 62, true)
    ReadDropInfo(list, "test:3", {
        itemHyperlink = second, allPassed = false, isTied = false, winner = greedWinner,
        rollInfos = {
            greedWinner, Info(nil, state.Greed, 30), Info(members[1], state.Pass),
            Info(members[3], state.Greed, 41), Info(members[4], state.Pass),
        },
    }, true)

    -- 굴리는 중인 판: 아직 고르는 사람이 있다(가장 최근 판이라 창에 먼저 보인다).
    ReadDropInfo(list, "test:2", {
        itemHyperlink = Pick(7) or second, allPassed = false, isTied = false,
        rollInfos = {
            Info(nil, state.NoRoll), Info(members[1], state.Greed), Info(members[2], state.Pass),
            Info(members[3], state.NoRoll), Info(members[4], state.NeedMainSpec),
        },
    }, true)

    if ns.IsKorean then
        print("    " .. L.LR_TEST_RESULT:format(#cases, read))
    else
        print("    " .. L.LR_TEST_RESULT:format(read, #cases))
    end
    for _, text in ipairs(failed) do
        print("    " .. (text:gsub("|", "||")))
    end
    for _, key in ipairs(broken) do
        print("    " .. L.testBroken:format(key))
    end
    local hasHistory = C_LootHistory and C_LootHistory.GetSortedInfoForDrop
    print("    " .. (hasHistory and L.LR_TEST_API_YES or L.LR_TEST_API_NO))
    -- 네 판은 같은 초에 들어가 한 묶음이 된다(한 넴드에서 템 4개가 나온 모습). 제목에 넴드 이름도 붙인다.
    for _, drop in ipairs(list) do
        drop.boss = L.LR_TEST_BOSS
    end
    SetView(list, nil)
    autoShown = false                 -- 테스트가 연 창은 저절로 닫지 않는다(끝난 판 3개는 토스트로 뜬다)
    ShowWindow()
    ns.Refresh()                      -- 본 창도 입찰·차비 칸으로 다시 그린다
end)

ns.slash = ns.slash or {}
ns.slash["입찰"] = ns.ToggleLootRolls
ns.slash.need = ns.ToggleLootRolls
ns.help = ns.help or {}
table.insert(ns.help, { ko = "/득 입찰", en = "/lootledger need", key = "HELP_LOOT_ROLLS" })

ns.onLoaded = ns.onLoaded or {}
table.insert(ns.onLoaded, function(db)
    if db.lootRollPopup == nil then
        db.lootRollPopup = true
    end
    -- 2026-12-06: 모두 굴린 뒤 저절로 닫기(초, 0은 끄기)와 템마다 토스트
    if db.lootRollAutoClose == nil then
        db.lootRollAutoClose = AUTO_CLOSE_DEFAULT
    end
    if db.lootRollToast == nil then
        db.lootRollToast = true
    end
    db.lootToastGrow = db.lootToastGrow or "down"     -- 토스트가 늘어나는 방향: "down" 또는 "up"
end)

-- 설정 > 애드온 > Loot Ledger > 전리품 주사위
ns.onSettings = ns.onSettings or {}
table.insert(ns.onSettings, function(category)
    if not (category and Settings and Settings.RegisterCanvasLayoutSubcategory) then
        return
    end
    local db = ns.GetDB()
    local page = CreateFrame("Frame")
    page.name = L.SETTINGS_LR_NAME
    local title = page:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", page, "TOPLEFT", 16, -16)
    title:SetText(ns.TITLE .. " · " .. L.SETTINGS_LR_NAME)
    local about = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    about:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -10)
    about:SetJustifyH("LEFT")
    about:SetSpacing(4)
    about:SetText(L.SETTINGS_LR_ABOUT)

    local popup = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    popup:SetSize(26, 26)
    popup:SetPoint("TOPLEFT", about, "BOTTOMLEFT", -4, -14)
    popup:SetScript("OnClick", function(self)
        db.lootRollPopup = self:GetChecked() and true or false
    end)
    local popupLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    popupLabel:SetPoint("LEFT", popup, "RIGHT", 4, 0)
    popupLabel:SetText(L.SETTINGS_LR_POPUP)

    -- 저절로 닫기(2026-12-06): 끄기, 5, 10, 30초. 라디오처럼 하나만 켠다.
    local closeHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    closeHeading:SetPoint("TOPLEFT", popup, "BOTTOMLEFT", 4, -14)
    closeHeading:SetText(L.SETTINGS_LR_AUTOCLOSE)
    local closeChecks, previous = {}, nil
    for _, seconds in ipairs(AUTO_CLOSE_CHOICES) do
        local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check.seconds = seconds
        check.label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
        check.label:SetText(seconds == 0 and L.SETTINGS_LR_AUTOCLOSE_OFF or L.SETTINGS_LR_SECONDS:format(seconds))
        if previous then
            check:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
        else
            check:SetPoint("TOPLEFT", closeHeading, "BOTTOMLEFT", -4, -6)
        end
        check:SetScript("OnClick", function(self)
            db.lootRollAutoClose = self.seconds
            for _, other in ipairs(closeChecks) do
                other:SetChecked(other.seconds == db.lootRollAutoClose)
            end
        end)
        table.insert(closeChecks, check)
        previous = check
    end
    local closeNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    closeNote:SetPoint("TOPLEFT", closeChecks[1], "BOTTOMLEFT", 4, -4)
    closeNote:SetJustifyH("LEFT")
    closeNote:SetSpacing(2)
    closeNote:SetTextColor(0.7, 0.7, 0.7)
    closeNote:SetText(L.SETTINGS_LR_AUTOCLOSE_NOTE)

    -- 템마다 토스트(2026-12-06)
    local toast = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
    toast:SetSize(26, 26)
    toast:SetPoint("TOPLEFT", closeNote, "BOTTOMLEFT", -4, -12)
    toast:SetScript("OnClick", function(self)
        db.lootRollToast = self:GetChecked() and true or false
    end)
    local toastLabel = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    toastLabel:SetPoint("LEFT", toast, "RIGHT", 4, 0)
    toastLabel:SetText(L.SETTINGS_LR_TOAST)
    local toastNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    toastNote:SetPoint("TOPLEFT", toastLabel, "BOTTOMLEFT", 0, -4)
    toastNote:SetJustifyH("LEFT")
    toastNote:SetSpacing(2)
    toastNote:SetTextColor(0.7, 0.7, 0.7)
    toastNote:SetText(L.SETTINGS_LR_TOAST_NOTE)

    -- 토스트가 늘어나는 방향(2026-12-06): 아래로(기본), 위로. 바꾸면 떠 있는 토스트도 바로 다시 놓는다.
    local growHeading = page:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    growHeading:SetPoint("TOPLEFT", toastNote, "BOTTOMLEFT", 0, -12)
    growHeading:SetText(L.SETTINGS_LR_GROW)
    local growChecks = {}
    previous = nil
    for _, grow in ipairs({ "down", "up" }) do
        local check = CreateFrame("CheckButton", nil, page, "UICheckButtonTemplate")
        check:SetSize(26, 26)
        check.grow = grow
        check.label = page:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
        check.label:SetPoint("LEFT", check, "RIGHT", 2, 0)
        check.label:SetText(L["SETTINGS_LR_GROW_" .. grow])
        if previous then
            check:SetPoint("LEFT", previous.label, "RIGHT", 16, 0)
        else
            check:SetPoint("TOPLEFT", growHeading, "BOTTOMLEFT", -4, -6)
        end
        check:SetScript("OnClick", function(self)
            db.lootToastGrow = self.grow
            for _, other in ipairs(growChecks) do
                other:SetChecked(other.grow == db.lootToastGrow)
            end
            if toastAnchor then
                LayoutToasts()
            end
        end)
        table.insert(growChecks, check)
        previous = check
    end
    local growNote = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    growNote:SetPoint("TOPLEFT", growChecks[1], "BOTTOMLEFT", 4, -4)
    growNote:SetJustifyH("LEFT")
    growNote:SetSpacing(2)
    growNote:SetTextColor(0.7, 0.7, 0.7)
    growNote:SetText(L.SETTINGS_LR_GROW_NOTE)

    local notes = page:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    notes:SetPoint("TOPLEFT", growNote, "BOTTOMLEFT", -26, -14)    -- 방향 줄은 토스트 항목 밑이라 26 들여 썼다
    notes:SetJustifyH("LEFT")
    notes:SetSpacing(3)
    notes:SetTextColor(0.7, 0.7, 0.7)
    notes:SetText(L.SETTINGS_LR_NOTES)

    local open = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    open:SetSize(150, 24)
    open:SetPoint("TOPLEFT", notes, "BOTTOMLEFT", 0, -16)
    open:SetText(L.SETTINGS_LR_OPEN)
    open:SetScript("OnClick", ns.FromSettings(OpenNewest))
    local reset = CreateFrame("Button", nil, page, "UIPanelButtonTemplate")
    reset:SetSize(150, 24)
    reset:SetPoint("LEFT", open, "RIGHT", 8, 0)
    reset:SetText(L.SETTINGS_LR_RESET)
    reset:SetScript("OnClick", function()
        db.lootRollPosition = nil
        if frame then
            PlaceFrame()
        end
        if ns.DockReset then
            ns.DockReset("lootRolls")        -- 처음 자리 = 본 창 오른쪽에 다시 붙이기
        end
        db.lootToastPosition = nil           -- 토스트 쌓는 자리도 처음(화면 위 가운데)으로
        if toastAnchor then
            PlaceToastAnchor()
        end
        ns.Say(L.LR_POSITION_RESET)
    end)

    local function Sync()
        popup:SetChecked(db.lootRollPopup ~= false)
        for _, check in ipairs(closeChecks) do
            check:SetChecked(check.seconds == (db.lootRollAutoClose or AUTO_CLOSE_DEFAULT))
        end
        toast:SetChecked(db.lootRollToast ~= false)
        for _, check in ipairs(growChecks) do
            check:SetChecked(check.grow == (db.lootToastGrow or "down"))
        end
    end
    Sync()
    page:SetScript("OnShow", Sync)
    Settings.RegisterCanvasLayoutSubcategory(category, page, L.SETTINGS_LR_NAME)
end)
