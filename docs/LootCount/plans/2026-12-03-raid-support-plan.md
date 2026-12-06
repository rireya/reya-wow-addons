# Loot Ledger 공격대 지원 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다(사용자: "이대로 진행"). 커밋과 push는 묻고 한다.
> 고칠 때마다 `python -I tools/check.py LootCount < /dev/null`를 돌린다. LootCount.lua의 맨 바깥 local은 173/200이다. 새 함수는 `view` 표나 `ns`에 둔다.
> 저장소에는 Death Log 0.2.0이 커밋되지 않은 채로 있다(다른 세션 작업). 그 파일은 건드리지 않는다.

**Goal:** 10·20·40인 공격대 주특 저득주에 맞춘다(설계: `2026-12-03-raid-support-design.md`).
- 공장 보관
- 득에서 빼기
- 부특 판과 부특 표시
- 공격대 득 등급
- 주사위 창 12줄과 [부르기]

**Architecture:**
- 득 세기는 LootCount.lua의 `Counts`와 템 메뉴·배지·AddLoot에서 한다.
- 판 종류와 [부르기]는 Rolls.lua에서 한다.
- 부르는 글과 전리품 담당자 판단은 MasterLoot.lua에서 한다.
- 거래로 옮길 때 보관을 지우는 일은 Trades.lua MoveItems에서 한다.
- 판단 함수는 Python 모의가 같은 이름(snake_case)과 같은 갈래로 흉내 낸다.

**Tech Stack:** WoW Forever Lua(16001), MenuUtil, Python 3 모의(`tools/testkit.py`)

---

### Task 1: 득 세기 모의 시험 먼저 (실패 확인)

- **파일:** `tests/LootCount/test_raid_count.py`
- 다음 함수를 시험한다.

| 함수 | 시험할 것 |
|---|---|
| `counts` | 표시와 설정의 조합 |
| `no_count_reason` | 까닭: reserved, recipe, held, manual, offspec, grade |
| `badge` | 우선순위 선 > 도 > 보 > 빼 > 부 > 차 |
| `hold_on_loot` | 공격대 + 나 + 설정 + 전리품 창(열림, 닫힌 뒤 15초) + 그 판에서 내가 이김 |
| `offspec_on_loot` | 남에게 준 템이고 지금 판이 그 템의 부특 판일 때 |
| `mark_target` | 내 몫 + 같은 아이디, 보관을 먼저, 오래된 것부터, 판 기록(sale) 없는 것 |
| `move_clears_held` | 거래로 옮기면 보관이 지워진다 |

- 기대: 흉내 함수가 없으니 NameError로 실패한다.

### Task 2: 득 세기 코드

- 흉내 함수를 쓰고 통과를 확인한다.
- LootCount.lua
  - `Counts`, 까닭(view.NoCountReason), 배지 2곳, 템 툴팁, 템 메뉴(빼기, 부특, 내 득으로)
  - AddLoot에 raid, held, offspec을 붙인다.
  - 내보내기: ns.MyKey, ns.MarkOffspec, ns.ResolveHeld
- MasterLoot.lua: 전리품 창 열림·닫힘 시각, ns.MasterLooting
- Trades.lua MoveItems: 옮길 때 held를 지운다.

### Task 3: 주사위 창 모의 시험 먼저 (실패 확인)

- **파일:** `tests/LootCount/test_raid_rolls.py`
- 다음 함수를 시험한다.

| 함수 | 시험할 것 |
|---|---|
| `round_kind` | 마지막에 나온 말. 한국어와 영어. 없으면 None |
| `mode_for` | 종류별 기본 규칙 |
| `max_rows`, `frame_height`, `thumb` | 줄 수와 높이와 스크롤 |
| `call_line` | 도안, 착귀, 공격대 주특·부특, 5인 |
| `announce_head` | 공지 첫 줄 |
| `master_looting` | 전리품 담당자 판단 |
| `finish_round` | 내가 이긴 판이면 보관 풀기 |

### Task 4: 주사위 창과 부르기 코드

- Rolls.lua
  - round.kind, ModeFor, RoundKind
  - 줄 12개를 만들고 MaxRows로 보인다.
  - 머리에 [부르기]와 [주특]/[부특]을 단다.
  - 공지 첫 줄. OnGroupChat이 글쓴이와 판 종류를 넘긴다.
  - NewRound는 지난 판을 마무리한다(내가 이겼으면 보관 풀기).
  - 내보내기: StartRollRound(link, kind), RoundFor(id)
  - "공격대" 설정 화면을 만든다.
- MasterLoot.lua: CallLine(link, kind)을 내보낸다. [주사위]는 왼쪽 클릭이 주특, 오른쪽 클릭이 부특이다.

### Task 5: 테스트 공격대 예시와 글 너비

- `/득 테스트 공격대`에 보관, 빼기, 부특 예시를 넣고, 주사위를 14명이 굴리게 한다.
- `export MSYS_NO_PATHCONV=1` 뒤 textwidth.py로 잰다.
  - 머리 단추: 부르기 48, 주특 36
  - 설정 글

### Task 6: 검사, 검토, 정리

- check.py, run_tests.py, privacy_check.py --all, CRLF
- 검토 에이전트에게 맡기고, 지적은 하나씩 확인한 뒤 고친다.
- LootCount CHANGELOG와 버전은 release 스킬로 맞춘다. 1.1.0을 제안한다.
- 기억 메모를 고친다. 커밋할지 묻는다.
