# 거래 정산 1단계 (거래 기록) 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다. 사용자가 "B안으로 시작"이라고 했다. 이 PC에는 git도 Lua도 없다.
> - 커밋 대신 바꾸기 전 파일을 스크래치패드에 백업한다.
> - 테스트는 두 가지다: 파이썬 모의와 문법 검사기(check_addon.py).
> - 게임 확인은 사용자가 한다.

**Goal:** 그 판 사람과 한 거래를 그 판 기록(session.trades)에 남기고, 거래 뒤 내 채팅창에 한 줄 띄운다. `/득 거래`로 목록을 본다.

**Architecture:**
- 새 파일 Trades.lua가 거래창 이벤트로 거래를 열고, 내용을 찍어 두고, 완료를 알아채서 붙인다.
- 완료 신호는 UI_INFO_MESSAGE의 ERR_TRADE_COMPLETE다. 보조로 둘 다 수락 + 창 닫힘 + 2초 안에 실패 없음 + 골드가 맞게 바뀜을 쓴다.
- LootCount.lua와 Entry.lua는 몇 줄만 바꾼다.
- 설계: `2026-11-23-trade-settlement-design.md`

**Tech Stack:** WoW Forever 애드온 Lua 5.1 (Interface 16001), 파이썬 3.13 (모의·검사 스크립트)

스크래치패드: `C:\Users\rirey\AppData\Local\Temp\claude\10075c0689ad163e\967114b9-6ce0-463f-b225-3c7d21738fd5\scratchpad` (아래 S)

---

### Task 1: 파이썬 모의로 동작 정하기

**Files:** Create `S\trades_sim.py`

모의는 Trades.lua와 같은 이름·같은 갈래로 짠다: Open, Snapshot, OnAccept, OnInfo, OnError, OnClosed, Finish, CanAttach, Attach, Money, TradeText. 이벤트 열과 가짜 게임 상태(거래 칸, 골드, GetMoney, 시계)를 넣고, 기록된 거래와 tradeReads를 본다.

확인할 경우와 기대:

1. **완료 문구**: 열기 → 템·골드 → 수락(1,0) → 수락(1,1) → 닫힘 → 닫힘 → 완료 문구
   - 1건 기록, via "msg", 금액·템 맞음.
2. **수락만**: 열기 → 수락(1,1) → 닫힘 → 닫힘 → 2초 → 내 골드가 받은 − 준 만큼 바뀜
   - 1건, via "accept".
3. **수락만, 골드가 안 바뀜**: 골드가 오간 거래에서 2초 뒤 GetMoney가 그대로
   - 기록 없음(noMoney).
4. **취소**: 열기 → 닫힘 → 닫힘 → 취소 문구
   - 기록 없음(cancel).
5. **실패 뒤 다시 수락**: 수락(1,1) → 가방 가득 → 수락(1,1) → 닫힘 → 완료 문구
   - 1건.
6. **연달아 분배**: A가 수락(1,1)로 닫힌 뒤 2초 안에 B가 열림
   - A는 B가 열릴 때 마무리(골드 확인 통과)되고, B는 완료 문구로 기록된다. 2건.
   - A의 2초 타이머는 B를 건드리지 않는다.
7. **붙이기 규칙**
   - 기록에 없는 사람, 마지막 활동 뒤 4시간 넘음, 기록 없음, 빈 거래는 모두 기록되지 않는다. tradeReads에 이유가 남는다.
8. **금액 글**

   | 코퍼 | 글 |
   |---|---|
   | 0 | 0골드 |
   | 5000000 | 500골드 |
   | 12345678 | 1,234골드 56실버 78코퍼 |
   | 50 | 50코퍼 |
   | 1000000000 | 100,000골드 |

9. **채팅 줄**

   | 거래 | 줄 |
   |---|---|
   | 판매 | 거래: 만두 · 받음 500골드 · 줌 [템] |
   | 분배 | 거래: 고구마칩 · 줌 375골드 |
   | 템 2개 | [템] x2 |

**Run:** `python -I S/trades_sim.py S/trades_sim.txt` → 마지막 줄 `ALL PASS (9 cases)`

### Task 2: Trades.lua

**Files:** Create `LootCount\Trades.lua`

모의와 같은 갈래로 쓴다.

**쓸 함수**
- LootCount.lua가 내보낸 것: ns.GetDB, ns.KeyOf, ns.ColoredName, ns.Say, ns.STALE_SECONDS, ns.TEST_MEMBERS, ns.ViewedSession(Task 3에서 더함).
- 읽기는 issecretvalue를 거치는 Read로 하고, 숨김 값은 tradeReads.secret에 센다.

**거래창 이벤트**
- TRADE_SHOW, TRADE_CLOSED, TRADE_ACCEPT_UPDATE, TRADE_MONEY_CHANGED, PLAYER_TRADE_MONEY, TRADE_PLAYER_ITEM_CHANGED, TRADE_TARGET_ITEM_CHANGED, UI_INFO_MESSAGE, UI_ERROR_MESSAGE.
- 이 이벤트들은 pcall로 등록한다(GameRolls.lua와 같은 방식).

**텍스트**: EN/KO로 둔다.
- TR_NOTICE "거래: %s", TR_GOT "받음 %s", TR_GAVE "줌 %s"
- TR_GOLD "%s골드", TR_SILVER "%d실버", TR_COPPER "%d코퍼", TR_ITEM_COUNT "%s x%d"
- TR_NONE, TR_LIST_HEAD, TR_LIST_TOTAL
- TR_TEST_API_YES/NO, TR_TEST_RESULT, TR_TEST_STRANGER
- HELP_TRADES

**/득 테스트** (ns.onTest)
- 거래 함수 6개(GetTrade{Player,Target}Item{Link,Info}, Get{Player,Target}TradeMoney)가 있는지 찍는다.
- 테스트 기록에 가짜 거래 4건을 실제와 같은 Attach 길로 넣는다.
  - 1번 파티원에게 템을 팔고 500골드를 받음
  - 2번에게 1,200골드 50실버를 받음
  - 3번에게 375골드를 줌
  - 기록에 없는 사람이 10골드를 줌 (건너뛰어야 함)
- 결과는 "3건 기록, 1건 건너뜀"이어야 한다.

**/득 거래, /lootledger trades**: 보고 있는 기록의 거래와 받은·준 합계를 찍는다. help 줄도 더한다.

### Task 3: LootCount.lua

**Files:** Modify `LootCount\LootCount.lua`. 바꾸기 전에 `S\backup_before_trades_<시각>`에 백업한다.

1. 내보내기 블록에 `ns.ViewedSession = ViewedSession`을 더한다.
2. ResetSession에서 `if session.trades then wipe(session.trades) end`를 rolls 지우기 다음에 넣는다.
3. 초기화 문구 recordCleared를 바꾼다.
   - KO: "득, 전리품 주사위, 거래를 지웠습니다"
   - EN: 거래(trades)를 더한다.
   - 초기화 확인 팝업 문구(popupReset)도 무엇을 지우는지 말하면 같이 맞춘다.

**Edit 스크립트:** 정확히 맞는 개수를 확인하고, CRLF면 멈춘다(지금까지와 같은 방식).

### Task 4: Entry.lua

**Files:** Modify `LootCount\Entry.lua` Merge (rolls 옮기기 다음)

```lua
    if current.trades then                -- Trades.lua의 거래 기록
        previous.trades = previous.trades or {}
        for _, trade in ipairs(current.trades) do
            table.insert(previous.trades, trade)
        end
    end
```

### Task 5: toc

**Files:** Modify `LootCount\LootCount.toc`. `MasterLoot.lua` 다음 줄에 `Trades.lua`를 넣는다.

### Task 6: 검사

```
python -I S/check_addon.py "<LootCount>/Trades.lua" GetTradePlayerItemLink GetTradeTargetItemLink GetTradePlayerItemInfo GetTradeTargetItemInfo GetPlayerTradeMoney GetTargetTradeMoney GetGameMessageInfo GetMoney ERR_TRADE_COMPLETE ERR_TRADE_CANCELLED ERR_TRADE_BAG_FULL ERR_TRADE_TARGET_BAG_FULL ERR_TRADE_MAX_COUNT_EXCEEDED ERR_TRADE_TARGET_MAX_COUNT_EXCEEDED TradeFrameRecipientNameText issecretvalue
```

- 기대: 블록 짝 OK, 모르는 이름 없음.
- LootCount.lua와 Entry.lua는 바꾸기 전과 검사 결과를 비교한다. 새 경고가 없어야 한다.

### Task 7: 마무리

- 기억(loot-ledger-trade-settlement)에 1단계를 만든 것과 게임 확인 방법을 적는다.
- 사용자 확인은 세 가지다.
  1. `/reload` → `/득 테스트`: 거래 함수 있음, 3건 기록·1건 건너뜀, 채팅 줄 3개.
  2. 파티원과 실제 거래 한 번 → 채팅 줄, `/득 거래`.
  3. 다시 `/reload` 하고 저장 파일의 session.trades와 tradeReads를 본다.
