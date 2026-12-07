# 본 창 번호(파티 자리 번호, 더 잘 보이게) 구현 계획

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** 본 창 이름 왼쪽 번호를 지금 그룹의 자리 번호로 바꾸고(정렬·스크롤과 상관없음), 밝고 한 단계 크게 보인다.

**Architecture:** 번호는 `BuildRows`가 사람마다 `entry.number`로 정한다. 지금 기록 화면이면 `PresentKeys()`가 지금 그룹 명단으로 자리와 번호를 만들고, 테스트면 가짜 파티원의 자리로 만든다. 계산은 순수 함수 `view.SeatNumbers` 하나다. 그리는 곳(`FillRow`, `view.FillCell`)은 `entry.number`만 쓴다.

**Tech Stack:** WoW Lua(포에버 koKR), Python 모의 시험(`tools/run_tests.py`, 표준 라이브러리만)

설계: `docs/LootCount/plans/2026-12-07-member-numbers-design.md`

이 PC에는 Lua 실행기가 없다. 시험은 Lua와 같은 갈래로 쓴 Python 모의이고, 모의의 칸 값은 LootCount.lua `view` 표를 읽어 맞춰 본다. 커밋은 사용자가 말할 때만 한다.

---

### Task 1: 정렬 모의에 "지금 자리" 넣기

**Files:**
- Modify: `tests/LootCount/test_member_sort.py` (`sort_rows`, `row`, 시험 하나 더)

**Step 1: 모의와 시험을 고친다**

`sort_rows`의 파티 순서 갈래: 자리는 `e["live"]`(지금 그룹에 있을 때의 지금 자리)가 있으면 그것, 없으면 `e["slot"]`(적어 둔 자리).

```python
def row(key, count=0, present=True, slot=None, name=None, live=None):
    return {"key": key, "count": count, "present": present, "slot": slot, "name": name or key, "live": live}


def test_party_order_uses_the_live_seat():
    rows = [row("Arden", slot=101, live=202), row("Bram", slot=102, live=101), row("Cato", slot=103, present=False)]
    assert keys(sort_rows(rows, "party")) == ["Bram", "Arden", "Cato"], "지금 그룹에 있으면 지금 자리로 정렬한다"
```

**Step 2: 돌린다**

Run: `python -I tests/LootCount/test_member_sort.py < /dev/null`
Expected: 7/7 통과(모의가 설계를 적은 것이라 바로 통과한다. Lua는 Task 3에서 같은 갈래로 맞춘다)

### Task 2: 번호 모의를 새 뜻으로 다시 쓰기

**Files:**
- Modify: `tests/LootCount/test_member_numbers.py` (전부 다시 쓴다)

**Step 1: 모의**

- `roster_slot(unit, position, subgroup)`: `view.RosterSlot`과 같다.
- `seat_numbers(seats)`: `view.SeatNumbers`. seats는 그룹 차례의 `(key, slot)`이다. 파티 = `slot // 100`이다. 파티가 있으면 `(파티 - 1) * 5 + 파티 안 차례`, 없으면 차례다. key가 None이어도 센다.
- `present_keys(roster)`: `PresentKeys`. roster는 GroupUnits 차례의 `(unit, key, subgroup)` 목록이고, None이면 그룹이 아니다. `(키 -> 지금 자리, 키 -> 번호)`를 돌려준다.
- `build_rows(members, view_index, roster, test=False)`: `BuildRows`의 번호·자리 갈래
  - 테스트: 나가지 않은 사람을 `member.slot` 차례로 놓고 `seat_numbers`로 센다.
  - `view_index == 0`: `present_keys`를 쓴다.
  - 그 밖: 번호가 없다.
- `fake_slot(order, raid)`: `RunTest`의 자리. 공격대면 `math.ceil(order / 5) * 100 + order`, 아니면 order다.
- `sort_rows(rows, mode)`: 파티 순서(지금 사람 먼저, `slot` 없으면 `member_slot`)와 득 적은 순. `test_member_sort.py`와 같은 갈래다.
- `ROW`, `CELL`: 칸 값. `view` 표와 같아야 한다.

**Step 2: 시험**

- `test_five_man_numbers`: 나 1, 파티1~2가 2~3
- `test_raid_numbers_skip_short_groups`: 1파티 3명은 1~3, 2파티는 6부터, 8파티 한 명은 36. 파티 안은 공격대 번호 차례다.
- `test_unread_name_keeps_its_seat`: 이름 못 읽은 자리도 센다(1, 3).
- `test_unreadable_group_counts_in_order`: 파티 번호를 못 읽으면 차례(1~3)
- `test_no_numbers_outside_the_live_group`
  - 나간 사람은 번호가 없고 흐리다.
  - 그룹이 아니면 아무도 번호가 없고 흐리지 않다.
  - 지난 기록(2)과 다음 판(-1)은 번호가 없다.
- `test_test_raid_numbers`: 40명 공격대 테스트에서 17번째가 나가면 16, 없음, 17, 18, 19, 그리고 21. 5인 테스트는 1~5다.
- `test_numbers_follow_people_not_the_sort`: 던전 밖에서 파티를 옮겼을 때
  - 파티 순서면 번호가 1, 6, 7, 없음 차례다.
  - 득 적은 순이어도 사람마다 번호가 같다.
- `test_row_layout`: 번호 칸 뒤에 이름이 온다. 이름 칸은 22~122(100) 그대로이고, 선입 아이콘(126) 앞에서 끝난다.
- `test_cell_layout_fits_and_does_not_overlap`: 겹치지 않고 188 안에 든다. 이름 폭은 68이다.
- `test_layout_matches_lua`: `ROW_*`, `CELL_*` 값을 LootCount.lua에서 정규식으로 읽어 모의와 맞춰 본다.

**Step 3: 돌려서 실패를 본다**

Run: `python -I tests/LootCount/test_member_numbers.py < /dev/null`
Expected: `test_layout_matches_lua`만 FAIL(Lua에 `ROW_NUM_X`가 없고 `CELL_NUM_X`가 2)

### Task 3: LootCount.lua 고치기

**Files:**
- Modify: `addons/LootCount/LootCount.lua`

**Step 1: `view` 표 칸 값**

- `CELL_NUM_X = 0`, `CELL_NUM_W = 17`, `CELL_NAME_X = 19`, `CELL_NAME_W = 68`. 주석에 12-07 변경을 적는다.
- 새 필드
  - `ROW_NUM_X = 0`, `ROW_NUM_W = 20`, `ROW_NAME_X = 22`, `ROW_NAME_W = 100`
  - `NUMBER_GRAY = 0.85`

**Step 2: `view.SeatNumbers`** (`view.RosterSlot` 바로 아래)

```lua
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
```

**Step 3: `PresentKeys`**

키 → 지금 자리 표와 키 → 번호 표를 함께 돌려준다.

```lua
local function PresentKeys()
    if not IsInGroup() then
        return nil
    end
    local present, seats = {}, {}
    for position, unit in ipairs(GroupUnits()) do
        local key = UnitExists(unit) and KeyOf(UnitName(unit)) or nil
        local slot = view.RosterSlot(unit, position)
        table.insert(seats, { key = key, slot = slot })
        if key then
            present[key] = slot
        end
    end
    return present, view.SeatNumbers(seats)
end
```

**Step 4: `BuildRows`**

```lua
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
    end
    local function Add(key, member)
        local here, slot
        if session.test then
            here = not member.absent
        else
            slot = present and present[key]
            here = not present or slot ~= nil
        end
        local entry = { key = key, member = member, items = {}, count = 0, present = here, slot = slot,
            number = numbers and numbers[key], claims = {}, claimList = {} }
```

정렬의 자리: `local slotA, slotB = a.slot or a.member.slot or math.huge, b.slot or b.member.slot or math.huge`

**Step 5: 그리기**

- `NewRow`: 번호는 `NewText(row, 12, view.NUMBER_GRAY, view.NUMBER_GRAY, view.NUMBER_GRAY)`이고 자리는 `view.ROW_NUM_X`, 폭은 `view.ROW_NUM_W`다. 이름은 `view.ROW_NAME_X`, `view.ROW_NAME_W`다.
- `view.NewCell`: 번호는 `NewText(cell, 11, view.NUMBER_GRAY, ...)`다.
- `FillRow`, `view.FillCell`: `xxx.number:SetText(entry.number or "")`
- 지울 것: `view.FillGrid`의 `cell.number:SetText((index > view.GRID_ROWS and total or 0) + scrollOffset + line)`와 그 주석, `Refresh`의 `row.number:SetText(index + scrollOffset)`

**Step 6: `RunTest`**

`member.slot = raid and math.ceil(slot / 5) * 100 + slot or slot`. 공격대 테스트는 5명씩 파티로 나눈다.

**Step 7: 검사**

Run: `python -I tools/check.py LootCount < /dev/null`
Expected: `LootCount: OK`(맨 바깥 local 175 그대로)

### Task 4: 모두 돌리기

Run:
- `python -I tools/run_tests.py < /dev/null`
- `python -I tools/privacy_check.py --all < /dev/null`
- `python -I tools/textwidth.py ko 12 "10" --room 20 < /dev/null`
- `python -I tools/textwidth.py ko 11 "10" --room 17 < /dev/null`

Expected: 모두 통과, 번호 폭 79%와 85%

### Task 5: 코드 리뷰

superpowers:code-reviewer에게 설계 문서, 이 계획, `git diff`를 준다. 고칠 것이 나오면 모의 시험부터 고친다.

### 리뷰 뒤 고친 것(2026-12-07)

코드 리뷰 판정은 "커밋해도 됨"이었다. 나온 것 중 아래를 고쳤다.

- 공격대에서 파티 번호를 하나라도 못 읽으면 번호를 비운다. 전에는 그럴듯한 틀린 번호가 나올 수 있었다.
- 읽힌 횟수를 센다: `view.CountRead`, `LootCountDB.reads.raidGroup.*`
- 다음 판 화면도 지금 그룹 번호를 쓴다(흐리기는 그대로).
- 시험
  - 줄 배치를 LootCount.lua의 `NAME_WIDTH`로 맞춘다.
  - 목록 차례 번호가 돌아오지 않는지 소스를 본다.
  - 테스트 갈래의 nil 확인을 Lua와 같게 했다.
- 문서
  - count-by-call 설계 8장 표시
  - forever-api.md
  - LootCount.lua 줄 배치 주석

### 게임에서 볼 것(사용자)

1. `/reload` 뒤 `/득 테스트`: 번호가 1~5다. 득 적은 순(… 메뉴)으로 바꿔도 사람마다 번호가 같다.
2. 공격대 테스트(40명): 번호가 1~19, 21~40이다. 나간 사람은 번호가 없다. 두 자리 번호가 잘리지 않는다.
3. 실제 파티나 공격대: 공격대 창 차례와 번호가 맞는다. 파티를 옮기면 바로 바뀐다.
