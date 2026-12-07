# 모집 중에 쓰는 판 구현 계획

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 던전 밖에서 그룹이 모이면(또는 … 메뉴 "새 판 시작") "던전 전" 판을 시작해, 모집 중의 선입·골팟·거래·명단을 그 판에 적는다.

**Architecture:** 판을 고르는 규칙은 순수 함수 네 개다(`view.GroupFormed`, `view.Attachable`, `view.IsEmptyRecord`, `view.KeepRecord`). 이벤트 쪽은 `view.SettleGroup`(로딩 화면)과 `view.OnGroupChanged`(그룹 변경)가 이 함수들로 `StartSession`을 부르거나 명단을 갱신한다. "던전 전" 판을 던전에 붙이는 길은 이미 있다(`CheckInstance`).

**Tech Stack:** WoW Lua(포에버 koKR), Python 모의 시험(`tools/run_tests.py`)

설계: `docs/LootCount/plans/2026-12-07-recruit-record-design.md`. 커밋은 사용자가 말할 때만 한다.

---

### Task 1: 모의 시험 먼저

**Files:**
- Create: `tests/LootCount/test_recruit_record.py`

**Step 1: 모의**

Lua와 같은 갈래로 쓴다.

- 순수 함수
  - `group_formed(was, now, settled)`: `was is False and now is True and settled is True`
  - `attachable(session, now)`: `session is not None and session["map"] is None and now - lastActive <= STALE`
  - `is_empty_record(s)`: items, claims, trades, rolls가 비었고 mode, payout이 None이다.
  - `keep_record(old)`
    - "던전 전" 판이면 `not is_empty_record`
    - 던전 기록이면 `items or members`
- `World` 흉내
  - 상태: `session`, `history`, `was`, `settle_at`, `clock`(GetTime), `now`(time), `in_group`(home), `in_instance`, `roster`
  - `settle()`: `view.SettleGroup`
  - `group_changed()`: `GROUP_ROSTER_UPDATE`. 차례는 `CheckInstance`, 그다음 `view.OnGroupChanged`다.
  - `start_session(map)`: `StartSession`
    - `keep_record`이면 이전 기록에 넣는다.
    - 명단을 채우고, 다음 판 선입을 옮긴다.
  - `check_instance(map)`: `view.Attachable`이면 붙이고, 아니면 다른 던전이거나 오래된 판일 때 새로 시작한다.

**Step 2: 시험**

- 판정 함수
  - `test_group_formed`: 혼자→그룹만 참이다. 그룹→그룹, 모름(None), 로딩 직후는 거짓이다.
  - `test_attachable`: 4시간 안의 "던전 전" 판만 참이다. 던전 기록, 오래된 판, 판 없음은 거짓이다.
  - `test_keep_record`: 명단만 있는 "던전 전" 판은 버린다. 선입, 거래, 주사위, 골팟, 정산 중 하나라도 있으면 남긴다. 던전 기록은 예전과 같다.
- 흐름
  - `test_group_forms_outside_starts_recruit_record`: 지난 던전 기록은 이전 기록으로 가고, 새 판은 map이 없고 명단이 그룹이다. 다음 판 선입도 옮긴다.
  - `test_roster_follows_group_while_recruiting`: 사람이 들어오면 명단에 들고, 마지막 활동 시각이 갱신된다.
  - `test_regroup_keeps_recruit_record`: 그룹이 깨졌다 다시 모여도 같은 판이다. 4시간이 지났으면 새 판이다.
  - `test_reload_does_not_start_record`: 로딩 직후 "혼자 → 그룹"은 시작하지 않는다. 로딩 때 상태를 모를 때도 시작하지 않는다.
  - `test_inside_instance_does_not_start`: 던전 안에서 그룹이 모이면 `CheckInstance`만 한다.
  - `test_enter_dungeon_attaches_recruit_record`: 들어가면 같은 판에 던전이 붙는다. 오래된 "던전 전" 판은 새 판으로 바꾼다.
  - `test_manual_new_record`: "새 판 시작"은 그룹이 이어지는 중에도 새 판을 연다. 빈 "던전 전" 판은 이전 기록에 남지 않는다.
- 소스 확인
  - `test_lua_wiring`
    - `PLAYER_ENTERING_WORLD` 쪽에 `view.SettleGroup()`가 있다.
    - `GROUP_ROSTER_UPDATE` 쪽에 `view.OnGroupChanged()`가 있다.
    - 그룹 판정에 `IsInGroup(LE_PARTY_CATEGORY_HOME)`를 쓴다(전장 같은 인스턴스 그룹 제외).
    - `recordNextDungeon`이 없다.

**Step 3: 돌린다**

Run: `python -I tests/LootCount/test_recruit_record.py < /dev/null`
Expected: `test_lua_wiring`만 FAIL

### Task 2: LootCount.lua

**Files:** Modify `addons/LootCount/LootCount.lua`

1. `StartSession` 바로 위에 묶음 주석과 함수를 둔다.
   - `view.SETTLE_SECONDS = 10`
   - `view.GroupFormed`, `view.Attachable`, `view.IsEmptyRecord`, `view.KeepRecord`
2. `StartSession`
   - `if view.KeepRecord(old) then` … 이전 기록에 넣는다.
   - 새 판을 만든 뒤 늘 `UpdateRoster(db.session)`을 한다.
   - `Say((mapID and (name or "?") or L.beforeDungeon) .. ": " .. (reason or L.recordNew) .. " |cff8f8f8f(" .. L.slash .. ")|r")`
   - 늘 `AttachNextClaims(db.session)`를 한다.
3. `CheckInstance`: 첫 갈래를 `if session and session.map == nil and view.Attachable(session, time()) then`으로 바꾼다.
4. `view.InHomeGroup()`, `view.SettleGroup()`, `view.OnGroupChanged()`, `view.NewRecord()`를 둔다. `OnGroupChanged`가 하는 일은 이렇다.
   - `IsInInstance()`면 아무것도 하지 않는다.
   - 그룹이 모였고 `view.Attachable`이 아니면 `StartSession(nil, nil, nil, L.recordGroupFormed)`
   - 그 밖에 home 그룹이고 "던전 전" 판이면 `UpdateRoster`를 하고 `lastActive = time()`
5. 이벤트
   - `PLAYER_ENTERING_WORLD`면 먼저 `view.SettleGroup()`을 부른다.
   - `GROUP_ROSTER_UPDATE`는 `CheckInstance()` 뒤에 `view.OnGroupChanged()`를 부른다.
6. … 메뉴: 정렬 아래 구분선 다음, 초기화 위에 `if not IsInInstance() then root:CreateButton(L.menuNewRecord, view.NewRecord) end`
7. 글
   - EN/KO `menuNewRecord`("Start a new record" / "새 판 시작")
   - EN/KO `recordGroupFormed`("group formed, started a new record" / "그룹이 모여 새 판을 시작합니다")
   - `tipMore` 둘째 줄에 새 판 시작을 넣는다.
   - `recordNextDungeon`은 지운다.
8. `python -I tools/check.py LootCount < /dev/null`. 모르는 이름이 진짜 API면 `tools/wow_globals.txt`에 넣는다.

### Task 3: 모두 돌리기와 리뷰

- `python -I tools/run_tests.py < /dev/null`
- `python -I tools/privacy_check.py --all < /dev/null`
- textwidth로 `tipMore` 둘째 줄을 잰다(툴팁은 줄바꿈하지 않으므로 기존 가장 긴 줄과 비교).
- superpowers:code-reviewer에게 설계, 계획, `git diff`를 준다.

### 게임에서 볼 것(사용자)

1. 혼자 마을에서 파티 초대 → 채팅에 "던전 들어가기 전: 그룹이 모여 새 판을 시작합니다", 본 창이 새 판(0득, 지금 파티)
2. 선입 적기, 골팟 바꾸기, 골드 거래 → 모두 새 판에. 지난 던전 기록은 `<`로 이전 기록에.
3. 던전 입장 → 같은 판에 던전 이름이 붙고 입장 안내가 뜬다.
4. `/reload` 직후에는 새 판이 생기지 않는다.
5. … 메뉴 "새 판 시작"(던전 밖에서만 보임)

### Task 4: 코드 검토 뒤 고치기 (2026-12-07)

설계 문서의 "코드 검토 뒤" 절을 따른다. 시험을 먼저 바꾸고(`tests/LootCount/test_recruit_record.py`), 그다음 코드를 고친다.

- 시험: `same_group`, `prune_departed`, `can_attach`, `has_traded_item`, `pick_record`와 그 흐름 시험 5개, 소스 확인 더하기
- LootCount.lua: `view.GroupKeys`, `view.SameGroup`, `view.PruneDeparted`, `view.CountEvent`, `view.OnGroupChanged` 갈래, 낡은 주석, `nextRun` 글
- Trades.lua: `HasTradedItem`, `PickRecord`, `Attach`의 지난 기록 알림, `Record`, 거래 목록 머리
- Payout.lua: 정산 창 제목
- 다시 돌리기: check, 시험, 이름 검사, `git diff --check`, `nextRun` 글 폭(선입 칸 250px, 11pt)

### Task 5: 다시 검토 뒤 고치기 (2026-12-07)

설계 문서의 "다시 검토 뒤" 절을 따른다. `view.GroupFormed`(Task 1~2)는 `view.StartOnForm`으로 바뀌었다.

- 시험: `start_on_form`, `owes_gold`, `pick_record`(이전 기록 목록을 받음), `World.complete`, `World.enter`가 `settle()`을 먼저 부름, 흐름 시험 2개, 소스 확인
- LootCount.lua: `view.StartOnForm`, `view.GroupKeys` 둘째 값, `view.OnGroupChanged`, `nextRun` 글, 주석
- Trades.lua: `OwesGold`, `PickRecord`
- Payout.lua: 정산 창 제목, `SETTINGS_PO_NOTES`

### 게임에서 더 볼 것(사용자)

6. 모집하다 그룹을 깨고 다른 사람들과 새로 모이면 새 판, 같은 사람을 다시 부르면 같은 판
7. 모집 중에 들어왔다 그냥 나간 사람은 명단에서 빠진다
8. 새 판이 생긴 뒤 지난 판 사람(새 그룹에 없음)이 골드를 주면 거래 알림 끝에 "지난 기록(…)에 적음"
9. 골팟 뒤 같은 사람들과 다시 모여 분배금을 주거나, "미납?"이던 사람이 골드를 주면 지난 기록에 적힌다
