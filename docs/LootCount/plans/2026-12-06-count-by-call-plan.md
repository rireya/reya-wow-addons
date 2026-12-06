# Loot Ledger 부른 대로 셈 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다(사용자: "이대로 진행"). 커밋과 push는 묻고 한다.
> 고칠 때마다 `python -I tools/check.py LootCount < /dev/null`를 돌린다. LootCount.lua의 맨 바깥 local은 200이 한도다.
> 새 함수는 `view` 표나 `ns`에 둔다. 모의 시험을 먼저 쓰고 실패를 본 뒤 흉내 함수와 Lua를 고친다.

**Goal:** 공장이 부른 대로 세고, 틀리면 누른다(설계: `2026-12-06-count-by-call-design.md`).

**Architecture:**
- 득 세기, 템 클릭, 메뉴, AddLoot는 LootCount.lua에서 한다. 새 필드는 `dist`, `call`, `manual`이다.
- 판 종류 셋, 채팅으로 여는 판, 지난 판 잠금, 동수자 재주사위는 Rolls.lua에서 한다.
- 부르는 글과 [주사위] 오른쪽 클릭 메뉴는 MasterLoot.lua에서 한다.
- Trades.lua는 고치지 않는다. 새 필드는 템 표와 함께 옮겨 간다.

**Tech Stack:** WoW Forever Lua, MenuUtil(`MenuResponse.Refresh`는 LFGForever가 쓰는 것을 확인), Python 모의(`tools/testkit.py`)

## 설계에서 더 정한 것

설계를 코드로 옮기며 정한 작은 것들이다. 모두 "마지막에 한 것이 이긴다"를 따른다.

- `call`을 붙이면 `manual`과 함께 예전 `noCount`도 지운다. `noCount`는 예전의 손으로 0득이기 때문이다.
- 템 메뉴에서 선입을 붙이거나 떼면 `manual`을 지운다. 손으로 1득인 템에 선입을 붙여도 밝게 남는 일이 없게 한다.
  - 거래나 획득 때 자동으로 맞추는 선입(MatchClaim)은 `manual`을 건드리지 않는다.
- 보관 템 툴팁은 넘길 때의 값(1득·0득)을 늘 보인다. 손으로 정했으면 "(손으로 정함)"을 붙인다.
  - 설계는 정했을 때만 보이라고 했다. 그러면 두 번 누른 뒤 줄이 사라져 0득인지 알 수 없다.
- 채팅으로 여는 판(4-1)에서, 같은 템 판에 굴림이 있고 종류도 같으면 판을 그대로 둔다.
  - "[템] 주특 굴려 주세요"를 다시 올려 재촉해도 굴림이 버려지지 않게 한다.
  - 종류가 다르면 새 판이다. 판이 끝났으면(닫힘, 30초 지남) 새 판이다.
  - 테스트 중에는 채팅 줄로 실제 판을 열지 않는다.
- 판이 붙인 기록을 판이 기억한다. 그래야 판 종류를 나중에 바꿔도 같은 기록이 바뀐다.
  - 채팅 판: 처음 `call`을 붙인 내 기록(`round.record`)
  - 시체 판: 그 판 동안 기록된 템(`round.records`). 넘긴 뒤 종류를 바꿔도 받은 사람 기록이 따라간다.
- ~~내가 다른 템 링크를 올리면 지금 판은 굴림이 없어도 닫힌다.~~ 코드 검토 뒤 고쳤다(아래). 닫지 않고 잠그기만
  한다(설계 4-2 그대로).
- 영어 5인 착귀 글 "everyone may /roll"을 "anyone may /roll"로 바꾼다. "everyone"이 전원 판 말이 되기 때문이다.

Task 5를 하며 더 정한 것:

- 애드온이 올린 줄(부르는 글, 결과 공지)이 내 채팅으로 돌아오면 종류 말을 읽지 않는다(`ns.WasSent`).
  - 결과 공지 첫 줄 "[템] · 주특 · 저득 우선"이 30초 뒤에 돌아오면 빈 새 판이 열리기 때문이다.
  - 맞추는 기준은 색과 링크 칸을 걷어 낸 보이는 글이고, 올린 뒤 10초까지다.
- 지난 판을 20개, 5분까지 남긴다(`pastRounds`). 넘기기 전에 다음 템을 불러도 AddLoot가 그 템의 판을 찾는다.
  - 판이 바뀔 때 승자를 정해 둔다(`winnerKey`).
- 아직 아무도 굴리지 않은 판은 첫 굴림을 60초까지 기다린다(전에는 30초).
  - 돌아온 부르는 글에서 종류를 읽지 않으니, 늦게 굴리면 부른 판을 잃기 때문이다.
  - [부르기], 전리품 나누기, 채팅으로 연 판, [새 판] 모두 같다.

코드 검토(Task 7) 뒤 고친 것:

- 부르지 않은 판(종류 말 없이 링크만 올리고 굴린 판)
  - 종류 버튼은 흐린 "없음"이다. 처음 누르면 주특이 된다. 결과 공지 첫 줄에도 종류를 쓰지 않는다.
  - 굴리는 중에 내가 종류 말로 부르면 굴림은 두고 종류만 붙인다(전에는 같은 종류면 "재촉"으로 보고 넘겼다).
- 부른 판에 같은 종류 줄이 또 오면, 끝난 판이어도 판을 그대로 둔다.
  - 손으로 쓴 결과 줄("[템] 주특 ○○님")로 승자를 잃지 않게 하려는 것이다.
  - 다시 굴리면 첫 굴림이 새 판을 연다.
- 다른 템 링크로 판을 닫는 것(`closed`, 다음 굴림은 새 판)은 굴림이 있는 판만이다.
  - 아무도 안 굴린 판에 내가 다른 템을 올리면 잠그기만 한다(`locked`). 종류 버튼과 규칙 메뉴만 잠기고, 굴림은 그 판으로 간다.
  - 앞 템 이야기로 올린 내 링크에, 막 부른 판이 닫혀 굴림이 엉뚱한 템 판으로 가던 것을 막는다.
  - 애드온이 올린 줄로는 닫지도 잠그지도 않는다.
  - 잠긴 판을 다른 종류로 다시 부르면 새 판이다(같은 종류는 아래 두 번째 검토 뒤).
- 돌아온 줄의 lastItem 종류는 지금 판이 그 템의 부른 판이면 그 종류다.
  - 30초 뒤 늦은 굴림이 여는 새 판도 부른 판으로 남는다.
- 지난 판은 아직 기록이 붙지 않은 판만 찾는다(`round.record`, `round.records`).
  - 5분 안에 또 나온 같은 템이 지난 판의 승자와 종류를 물려받지 않게 한다.
  - 승자는 마무리(보관 풀기) 전에 정해 둔다.
- MarkTarget: 보관이 없으면 아직 부른 판이 없는 내 템 가운데 새것을 고른다.
  - 시체에 있는 같은 템을 채팅으로 불렀을 때, 부른 대로 센 지난 템의 득이 바뀌지 않게 한다.
  - 검토는 "전리품 창에 그 템이 있으면 시체 판으로 보라"고도 했지만 하지 않았다. `ns.MasterLooting`은 창이 열려 있는 동안 이미 내가 먹은 템에도 참이라, 공장 보관 템을 채팅으로 부르는 길이 깨진다.
- 손으로 "나눌 템으로 보관"할 때 붙인 dist(`handDist`)는 보관을 풀 때 뗀다.
- `view.PlainLine`은 포에버 링크 색 `|cnIQ4:`도 걷는다.
- 창의 상태 줄은 AddRoll과 같은 시간을 쓴다(빈 판 60초). 한국어 "마지막 굴림 %d초 전"은 "%d초 전 굴림"으로 줄였다. 동수자만 판에서 줄이 넘쳤기 때문이다.
- 1.1.0의 보관 템(dist 없음)은 따로 옮기지 않는다. 1.1.0은 아직 게임에서 쓰지 않았다.

두 번째 코드 검토 뒤 고친 것:

- 같은 템의 새 판은 지금 판에서 출처와 기록을 이어 받는다(`CarryFrom`, 채팅 새 판과 늦은 굴림이 여는 판).
  - 다른 종류로 다시 부르면 처음 붙인 기록이 새 종류로 바뀐다. MarkTarget은 이미 부른 템을 고르지 않기 때문이다.
  - 시체 판 뒤에 늦은 굴림이 연 판도 시체 판이다. 내 가방의 같은 템을 고치지 않는다.
  - 기록은 아직 가지 않았고 승자가 없을 때만 잇는다. 보관이 아닌 템(5인 기록)은 승자가 있어도 잇는다(내가 이긴 판은 빼고).
  - 승자가 정해진 판의 보관 템은 그 승자 몫이다. 같은 템을 또 부르면 다음 템이다.
- MarkTarget은 보관 템 가운데 아직 부른 판이 없는 템을 먼저 고른다.
  - 같은 템 둘을 차례로 부르면 두 번째 부름이 둘째 템에 붙는다. 앞 판 승자의 템을 고쳐 쓰지 않는다.
- 같은 템·같은 종류 줄은 닫히거나 잠긴 판이어도 판을 그대로 둔다. 손으로 쓴 결과 줄이 정해진 판을 갈지 않게 한다.
  - 판의 템이 이미 갔거나(시체에서 나눔, 거래로 넘김) [결과 공지]로 승자를 알렸으면 새 판이다. 같은 템 두 번째 부름이다.
  - 아무도 안 굴린 잠긴 판을 같은 종류로 다시 부르면 그 판을 다시 지금 판으로 둔다(잠금을 푼다).
- AddLoot가 보는 지금 판의 승자가 그 판에서 이미 템을 받았으면 승자로 보지 않는다. 그 뒤에 내가 얻은 같은 템은 보관이다.
- 창의 상태 줄: 아직 아무도 안 굴린 판은 "굴림 기다리는 중", 닫힌 판은 "이번 판 끝".
- 툴팁: "없음"은 부르지 않은 판이고, 그런 판에서 내가 나눈 템만 득으로 안 센다. 잠긴 판은 "다른 템으로 넘어간 판"이다.

세 번째 코드 검토 뒤 고친 것("커밋해도 됨", 작은 지적 넷):

- 늦은 굴림이 연 판은 기록에 부른 판을 붙이지 않는다. 판 종류만 잇는다.
  - 붙이는 것은 판이 둔(ChatCall "keep") 내 줄, 곧 지난 판의 마지막 굴림 뒤에 쓴 내 줄일 때만이다.
  - 돌아온 줄(`lastItem.sent`)이나 지난 판의 부름이면 늦은 굴림이다.
  - 고치기 전에는 늦은 굴림이 둘째 보관 템에 부른 판을 붙였다. 그 뒤 둘째 템을 다른 종류로 부르면 MarkTarget이 첫 보관 템으로 돌아가, 앞 판 승자의 템 종류가 바뀌었다.
- 판의 템이 이미 갔으면 출처도 잇지 않는다. 나눈 시체 판 뒤에 부른 가방 템이 시체 판이 되어 부른 판을 못 받던 것을 막는다.
- 모의 `held_target`(FinishRound가 쓰는 ns.ResolveHeld)도 MarkTarget처럼 아직 부른 판이 없는 보관 템을 먼저 고른다. Lua는 이미 그랬다.
- 연쇄 시험 `test_two_copies_with_late_roll`을 더했다. 고치기 전 동작이면 실패하는 것을 확인했다.

하지 않은 것:

- 전리품 창의 칸으로 시체 판을 알아내기. 포에버에서 칸이 어떻게 바뀌는지 게임에서 본 적이 없다.
- 지금 판에 나이 제한 두기.
- 굴림이 있는 판에 내 다른 템 링크가 오면 지금처럼 닫는다. 잠그기만 하자는 의견은 따르지 않았다.
- 알려진 빈틈. 틀리면 본 창의 템 아이콘으로 고친다.
  - 같은 템 둘을 한 판에서 위 두 명이 받고, 다음 템을 부른 뒤에 넘기면 둘째 템이 0득일 수 있다.
  - 같은 템 둘을 [결과 공지] 없이, 넘기기 전에, 마지막 굴림 뒤 30초 안에 같은 종류로 다시 부르면 굴림이 앞 판의 다시 굴림이 된다.
  - 승자가 난 뒤 보관 템을 다른 종류로 다시 부르면, 같은 템이 둘일 때 둘째 템에 붙는다.
  - [새 판]은 다시 굴리기용이다. 같은 템 두 번째를 [새 판]으로 굴리면 그 판의 기록을 이어 받아, 첫 템을 받은 내가 또 이겨도 보관으로 남는다. 두 번째 템은 [부르기]나 채팅으로 다시 부른다.
  - 전부터 있던 것(이번에 생긴 것이 아니다):
    - 부르지 않은 채팅 판에서 이긴 내가 시체의 템을 직접 먹어도, 판 마무리가 다른 보관 템 하나를 더 푼다.
    - [주기]의 승자 줄(`ns.RollWinner`)은 같은 시체의 둘째 템에도 첫 승자를 맨 위에 둔다.
    - 같은 템 둘을 모두 부른 뒤 넘기면, 첫 템의 기록이 새 판 쪽에 붙는다(RoundFor가 지금 판을 먼저 본다).

## Task 1: 득 세기 모의 시험 먼저 (실패 확인)

- 새 파일 `tests/LootCount/test_count_by_call.py`. 흉내 함수는 아직 쓰지 않는다.

| 흉내 함수 (Lua) | 시험할 것 |
|---|---|
| `call_of` (view.CallOf) | `call`, 예전 `offspec`은 "off" |
| `auto_counts` (view.AutoCounts) | 예전 빼기, 선입·도안, 나눈 템(주특만, 부특은 설정, 전원·없음은 0), 그 밖(전원 0, 부특 설정, 등급) |
| `counts_unheld`, `counts` | 보관 > 손으로 > 자동 |
| `no_count_reason` | counts와 맞는지(모든 조합), 차례, 새 까닭 all·uncalled |
| `badge` | 손으로 0득 "빼", 손으로 1득 없음, 보관이면 "보", 부른 부특 "부" |
| `toggle_count` | 뒤집기, 자동과 같아지면 지움, 보관 템은 넘길 값, 예전 빼기 정리 |
| `set_call` | manual·offspec·noCount 지움 |
| `toggle_reserve` | 선입 붙이고 떼면 manual 지움 |
| `loot_flags` (AddLoot) | 나눈 템은 받은 사람 상관없이, 보관은 내 템만, 판 종류는 정해 부른 판만 |
| `recordable` (view.Recordable) | 획귀, 공격대에서 나눈 착귀, 등급, 퀘스트 |
| `mark_call` (ns.MarkCall) | 보관 먼저, 부른 판 붙이기 |

- 실행: `python -I tests/LootCount/test_count_by_call.py < /dev/null` → NameError로 실패해야 한다.

## Task 2: 득 세기·클릭·메뉴 코드

- 흉내 함수를 쓰고 통과를 본다. `test_raid_count.py`는 새 셈으로 고친다.
  - counts, no_count_reason, badge는 test_count_by_call.py의 것을 쓴다.
  - offspec_on_loot는 loot_flags로 옮긴다. 거래 시험은 부른 판(call)이 따라가는지 본다.
- LootCount.lua
  - view.CallOf, view.AutoCounts, view.CountsUnheld, `Counts`
  - view.NoCountReason, view.REASON_TIPS(all, uncalled), view.Mark
  - view.ToggleCount, view.SetCall, ToggleExcluded(manual 지움)
  - IconClick 왼쪽 클릭 → ToggleCount
  - ItemTooltip: 보관이면 넘길 값, 손으로 1득 줄, 안내 줄 글
  - OpenItemMenu: 빼기·부특 단추를 뺀다. 보관 이름을 바꾸고, 손으로 보관하면 공격대 기록에서 `dist`
  - OpenMemberMenu: 템마다 1득 체크(보관 꼬리표, 20줄이 넘으면 스크롤, `MenuResponse.Refresh`)
  - AddLoot: dist, held, call, round.records
  - 내보내기: ns.MarkOffspec 대신 ns.MarkCall, ns.SetCall
  - 글: tipItemClick, tipNoCount, tipManualCount, tipAll, tipUncalled, tipHandOut*, reasonWord_all·uncalled, menuUnhold, menuCountTitle. 안 쓰는 menuNoCount·menuCountAgain·menuOffspec·menuUnmarkOffspec는 지운다.

## Task 3: 판 종류 셋 모의 시험 먼저 (실패 확인)

- `tests/LootCount/test_raid_rolls.py`를 고친다.

| 흉내 함수 | 시험할 것 |
|---|---|
| `round_kind` | 전원·everyone, "모두"는 아님, 마지막 말 |
| `mode_for` | 전원은 설정과 상관없이 높은 수 |
| `next_kind` | 주특 → 부특 → 전원 → 주특 |
| `call_line` | 공격대 착귀 주특, 전원(득 안 셈), 공격대 착귀 부특, 5인 착귀는 그대로, 도안 |
| `announce_head` | "· 전원 · 높은 수" |
| `set_kind_call` | 고른 판은 그 기록, 채팅 판은 MarkTarget을 기억, 시체 판은 받은 기록들, manual 지움 |
| `round_for` | explicit와 records를 넘긴다 |
| `redo` | explicit, records, only를 넘긴다 |

## Task 4: 판 종류 셋·부르는 글 코드

- Rolls.lua
  - ALL_WORDS, RoundKind 셋, ModeFor("all"), NEXT_KIND, ToggleKind 돌기
  - 종류 버튼 글(전원 색), [부르기] 하위 메뉴에 전원
  - SetKind → round.explicit, MarkRound(record, records, MarkCall)
  - CallItem → ns.SetCall, AddRoll의 새 판 → explicit와 MarkCall
  - ns.StartRollRound(explicit), ns.RoundFor(explicit, records)
  - 글: ROLL_KIND_all, ROLL_HEAD_all, ROLL_CALL_ALL, 종류·부르기 툴팁
- MasterLoot.lua
  - CallLine: 공격대 착귀, 전원. ML_CALL_ALL, ML_CALL_MAIN_BOE, 영어 ML_CALL_ANY
  - [주사위] 오른쪽 클릭 → 부특·전원 메뉴, ML_CALL_TIP 마지막 줄

## Task 5: 판 바로잡기 (모의 먼저, 그다음 코드)

- 모의
  - `test_raid_rolls.py`: `chat_call`(adjust, keep, new, 테스트 중 없음), `close_on_link`, `rematch_only`
  - 같은 파일: `plain_line`·`was_sent`(돌아온 줄), `round_for(past=)`(지난 판), `round_fresh`(빈 판 60초)
  - `test_rolls_rules.py`: `rank(..., only=)`로 동수자 아닌 굴림이 빠지는지
- Rolls.lua
  - OnGroupChat: 4-1 판 열기, 내 다른 링크로 닫기
  - ToggleKind·OpenModeMenu: 닫힌 판이면 바꾸지 않는다. 버튼을 흐리게 하고 툴팁에 "지난 판"
  - Rank: round.only, Flags "동수자 아님", 상태 줄 "동수자만"
  - [새 판]: RematchOnly. 툴팁 둘째 줄

## Task 6: 착귀 기록·설정·테스트 예시

- AddLoot가 view.Recordable을 쓴다(공격대에서 나눈 착귀).
- 공격대 설정 글: 득 등급은 내가 나누지 않은 템, 보관 설명, 안내 글
- view.TestRaidMarks와 testRaidMarks 글: 모두 나눈 템으로 치고 주특, 보관, 부특 판, 전원 판, 부른 판 없음, 손으로 1득
- `export MSYS_NO_PATHCONV=1` 뒤 textwidth.py로 설정 글과 단추 글을 잰다.

## Task 7: 검사와 코드 검토

- check.py, run_tests.py, privacy_check.py --all, CRLF 확인
- 검토 에이전트(superpowers:code-reviewer)에 맡기고, 지적은 하나씩 확인한 뒤 고친다.
- 게임에서 볼 것을 정리한다. CHANGELOG와 버전은 사용자가 원하면 release 스킬로 한다. 커밋할지 묻는다.
