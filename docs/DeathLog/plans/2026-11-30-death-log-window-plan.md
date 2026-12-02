# Death Log 0.2.0 창 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다(사용자: "이대로 진행"). 커밋과 push는 묻고 한다.
> 고칠 때마다 `python -I tools/check.py DeathLog < /dev/null`를 직접 돌린다. Claude 훅은 세션이 저장소에서 시작했을 때만 돈다.

**Goal:** 채팅 두 줄 대신, 죽음 하나를 크게 보이는 창을 만든다. 플레이어와 얽힌 죽음이면 저절로 뜬다(설계: `2026-11-30-death-log-window-design.md`).

**Architecture:**
- 기록 쪽 `DeathLog.lua`는 그대로 두고, 채팅 줄만 뺀다. 도우미는 `ns`로 내보낸다.
- 창은 새 파일 `Window.lua`에 둔다. 창 그리기와 상관없는 판단과 글 만들기는 이름 있는 작은 함수로 나눈다.
- 그 함수들을 Python 모의가 같은 이름(snake_case), 같은 갈래로 흉내 낸다.

**Tech Stack:** WoW Forever Lua(인터페이스 16001), MenuUtil, GameTooltip, Python 3 모의(`tools/testkit.py`)

---

### Task 1: 모의 시험 먼저 (실패 확인)

- **파일:** `tests/DeathLog/test_window.py`(새로 만든다), `tests/DeathLog/test_death_log.py`
- test_window.py에는 시험만 먼저 쓴다. 흉내 함수가 아직 없으니 NameError로 실패해야 한다. 기대값은 아래와 같다.
  - `step`
    - 1에서 휠을 위로 굴리면 1이다. 아래로 굴리면 2다.
    - 끝에서는 멈춘다. 기록이 없으면 None이다.
  - `ago_text`
    - 가장 새 시각 105.0에서 103.8을 빼면 "1.2초"다.
    - 숫자가 아니면 None이고, 빼서 음수면 "0.0초"다.
  - `amount_text`
    - 피해 1234는 "-1,234", 치유 800은 "+800"이다.
    - 숨김 값이면 None이다.
  - `hit_label`
    - 마지막 일격이면 넘친 피해를 붙인다: "사악한 일격 (넘침 320)".
    - 때린 사람이 있으면 " · Arden Vale"을 붙인다.
    - 빈 이름에 SWING이면 "근접 공격", 이름 없는 치유면 "치유"다.
  - `killer_index`
    - GUID가 같거나 "이름 성"이 같으면 그 번호다.
    - 치유 줄은 건너뛴다. 때린 사람 정보가 없거나 숨김이면 None이다.
  - `enemy_status`: ("죽임 · 나를 노림", True), ("나를 노림", True), ("12초 전", False)
  - `enemy_info`: "도적 60 <새벽빛>"이다. 직업이 없고 레벨이 -1이면 "??"다.
  - `window_height`
    - 빈 구역도 한 줄로 친다: (0, 0)은 (1, 1)과 같다.
    - (5, 10)은 384다.
  - `hits_note`
    - 공격이 있으면 None이다.
    - recap이 nil이면 "읽는 중…"이고, 까닭이 있으면 "못 읽었습니다 (noEntry)"다.
  - `opens_at_death`: 알림이 켜져 있고 근처 적이 있을 때만 참이다.
  - `opens_after_recap`: 알림이 켜져 있고, 아직 띄운 적이 없고, 플레이어 죽음일 때만 참이다.
  - `enemy_tip_lines`: 이름, "종족 · 직업 · 레벨 N", 길드, 본 때, 노린 때, 대상으로 잡음, 죽인 사람, 이 차례로 나오고 색이 맞는다.
  - `death_label`, `menu_label`, `enemy_summary`
    - "11/29 14:32 · 엘윈 숲 · 골드샤이어"
    - "1. … · 적 3명, Arden Vale 나를 노림"
- test_death_log.py
  - 채팅 줄 흉내(enemy_name, enemy_label, near_line, first_line, hit_text)를 뺀다.
  - `hit_name`을 시험한다: 기술 이름, 근접, 빈 이름, 이름 없는 치유, 알 수 없음.
  - `should_announce`를 `is_player_death`로 바꾼다.
  - 적 기록의 `guid`가 저장용으로 옮겨지는지 본다.
- 실행: `python -I tools/run_tests.py < /dev/null`
- 기대: test_window.py가 실패한다(NameError).

### Task 2: 모의 함수 (통과 확인)

- **파일:** 같은 두 시험 파일
- Task 1의 기대값대로 흉내 함수를 쓴다. 글은 DeathLog.lua의 KO 표와 같게 한다.
- 실행은 같다. 기대: 16 + 1 = 17개 파일이 통과한다.

### Task 3: 기록 쪽 고치기

- **파일:** `addons/DeathLog/DeathLog.lua`
- `local ADDON_NAME, ns = ...`
- 채팅 줄 함수를 뺀다. `HitText`는 `HitName`이 되고, `ShouldAnnounce`는 `IsPlayerDeath`가 된다.
- 다음 두 곳에서 창을 부른다. 창 쪽이 오류를 내도 기록은 남게 보호 안에서 부른다.
  - `Announce` 자리에서 `ns.OnRecapDone(death)`
  - 죽음 저장 끝에서 `ns.OnDeathSaved(death)`
- `NoteUnit`이 `guid`를 적게 한다(enemyGUID로 센다). `SnapshotEnemies`가 `guid`를 옮긴다.
- 슬래시 명령을 이렇게 바꾼다.
  - 빈 칸이면 `ns.ToggleWindow()`
  - 숫자면 `ns.ShowDeathAt(n)`. 없는 번호면 NO_SUCH를 쓴다.
  - 확인이면 `ShowCheck`. 적 GUID 줄을 더한다.
- 설정 페이지의 글을 바꾼다. EN/KO 표에서 쓰지 않는 글은 빼고 창 글을 더한다.
- 도우미를 `ns`로 내보낸다.

### Task 4: 창

- **파일:** `addons/DeathLog/Window.lua`(새로 만든다), `addons/DeathLog/DeathLog.toc`(Window.lua를 더한다)
- Task 2의 흉내 함수와 같은 이름(PascalCase), 같은 갈래로 짠다.
- 창 바탕은 LootCount.lua와 같은 방식으로 만든다: Decorate, Divider, NewText, 납작한 단추.
- 창이 하는 일
  - 위쪽 줄은 메뉴(스크롤 20줄), 끌기, 툴팁을 맡는다. 창 위의 휠로 앞뒤 죽음으로 넘긴다.
  - 줄은 미리 만든다: 공격 5줄, 적 10줄. 적 줄에는 툴팁과 휠이 있다.
  - 높이는 바뀐다. 자리는 왼쪽 위 기준으로 저장한다. Esc로 닫힌다(UISpecialFrames).
- 그리기는 `ns.Guarded("window", …)` 안에서 한다.
- 결과: `python -I tools/check.py DeathLog < /dev/null`가 OK다. 새 전역은 확인한 뒤에만 wow_globals에 넣는다.

### Task 5: 글 너비

- `python -I tools/textwidth.py ko|en 크기 "글" --room 칸`으로 고정 글을 잰다.
  - 적 줄 오른쪽 칸(120)
  - 칸 이름(피해 80, 죽기 전 58)
  - 번호(48)
  - 안내 글
- 넘치면 글을 줄이거나 칸을 넓힌다.

### Task 6: 검사

- `check.py`, `run_tests.py`, `privacy_check.py --all`, CRLF 없음

### Task 7: 코드 검토

- 검토 에이전트에게 Window.lua와 DeathLog.lua의 바뀐 곳을 맡긴다. 게임에서 돌릴 수 없으니 정적으로 읽는다.
- 지적은 superpowers:receiving-code-review대로 하나씩 확인하고 고친다.

### Task 8: 0.2.0 정리

- release 스킬 순서를 따른다: TOC 버전, CHANGELOG, 검사, zip.
- 함께 고칠 문서
  - README 표의 Death Log 줄
  - `docs/forever-api.md`: SetScrollMode, 죽음 기록 시각 단위(초), FontString과 숨김 값
  - release 스킬의 애드온 목록에 DeathLog를 넣는다.
- 기억 메모를 고친다. 커밋할지는 묻는다.
