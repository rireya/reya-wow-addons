# 애드온 저장소와 하네스 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다. 사용자가 설계를 보고 "이대로 진행"이라고 했다(설계: `2026-11-29-addon-harness-design.md`).
> - 커밋은 사용자가 말할 때만 한다. 계획의 "확인" 단계는 커밋 대신 `git status`로 본다.
> - Python 스크립트는 Write 도구로 만들고, `python -I <파일> < /dev/null`로 돌린다. `python -`는 이 PC에서 멈춘다.
> - 게임은 사용자가 확인한다. 게임 폴더를 건드리는 건 Task 12 하나뿐이고, 원래 폴더는 백업한다.

**Goal:** 직접 만든 포에버 애드온 4개를 공개 git 저장소로 옮긴다. 검사 도구, Claude 자동 검사, 모의 시험, zip 묶기, 게임 연결을 갖춘다.

**Architecture:** 저장소의 `addons/<이름>`이 원본이고, 게임 AddOns 폴더에는 정션만 둔다. 도구는 모두 `tools/`의 Python 3 표준 라이브러리 스크립트이고, 공통 부분은 `tools/common.py`에 둔다. 도구가 맞게 도는지는 `tests/tools/`의 시험으로 보고, 애드온 동작은 `tests/<애드온>/`의 모의 시험으로 본다.

**Tech Stack:** Python 3.13 (표준 라이브러리만), git 2.52, Windows 정션(`mklink /J`), Claude Code 훅(PostToolUse)과 기술(skills)

---

### Task 1: 뼈대

**Files:** Create `.gitignore`, `.gitattributes`, `addons/`, `docs/LootCount/plans/`, `tests/tools/fixtures/`, `tools/hooks/`, `tools/githooks/`, `.claude/skills/release/`

- `.gitignore`: `.local/`, `dist/`, `__pycache__/`, `*.pyc`, `WTF/`, `SavedVariables/`, `*.bak`, `Thumbs.db`
- `.gitattributes`: `* text=auto eol=lf`. 바이너리(`*.tga *.blp *.ttf *.ogg *.mp3 *.zip *.png`)는 `binary`로 둔다.
- 확인: `git status`에 두 파일이 보인다.

### Task 2: tools/common.py (경로, 설정, TOC 읽기)

**Files:** Create `tools/common.py`, Test `tests/tools/test_common.py`

- `REPO`: 저장소 루트(이 파일 기준)
- `ADDONS`: `REPO/addons`
- `addon_names()`: `addons/` 아래에 `<이름>/<이름>.toc`가 있는 폴더 이름들
- `load_config()`, `save_config(cfg)`: `.local/config.json`. 기본값은 `{"forever": "R:/Blizzard/World of Warcraft/_forever_"}`.
- `read_toc(path)`: `{"meta": {"Interface": ..., ...}, "files": ["LootCount.lua", "Libs\\LibStub\\LibStub.lua", ...]}`. 빈 줄과 `#` 줄은 넘긴다. `## Key: value`는 meta에 담는다.
- `lua_files(addon)`: TOC 목록을 따라 Lua 파일 경로를 모은다. `.xml`이면 `<Script file=…/>`과 `<Include file=…/>`를 따라 들어간다.
- 시험: 임시 폴더에 가짜 TOC와 XML을 만들어 `read_toc`, `lua_files`를 확인한다.

### Task 3: tools/check.py와 tools/wow_globals.txt

**Files:** Create `tools/check.py`, `tools/wow_globals.txt`, Test `tests/tools/test_check.py` (+ `tests/tools/fixtures/*.lua`)

- `strip_lua(text)`: 주석(`--`, `--[[ ]]`, `--[==[ ]==]`)과 문자열(`"…"`, `'…'`, `[[…]]`, `[==[…]==]`)을 빈 문자열로 바꾼다. 줄 수는 그대로 둔다(줄 번호 보고용).
- 블록 짝 검사
  - `function`, `if`, `do`, `repeat`, `(`, `{`, `[`를 쌓고, `end`, `until`, `)`, `}`, `]`로 꺼낸다.
  - 짝이 틀리거나 남으면 줄 번호와 함께 실패로 본다.
- 모르는 전역 이름
  - `(?<![\w.:])이름`인 토큰에서 아래 이름을 뺀다.
    - 키워드
    - local로 만든 이름
    - 함수 매개변수(`function a.b:c(x, y)`도 포함)
    - for 변수
    - 표 필드(`이름 =`)
    - `wow_globals.txt`의 이름
    - TOC의 SavedVariables 이름
  - 남은 이름이 있으면 실패로 본다. Libs 폴더 파일은 이 검사를 하지 않는다.
- 맨 바깥 local 수: 0열 `local` 줄의 이름 수를 센다. 190개 이상이면 경고, 200개 이상이면 실패다.
- 그 밖의 검사
  - CRLF가 있으면 실패
  - TOC 필수 meta(Interface, Title, Version) 없음: 실패
  - Notes, Notes-koKR, Category 없음: 경고
  - TOC 목록의 파일이 없으면 실패
  - 목록에 없는 .lua 파일이 있으면 경고
- 사용법: `python -I tools/check.py [애드온...]`. 모두 통과하면 종료 코드 0, 실패가 있으면 1이다.
- 시험(먼저 쓰고 실패 확인 → 구현 → 통과)
  - 블록 짝 오류 파일 → 실패, 줄 번호 맞음
  - 모르는 이름 `UnitNmae` → 실패
  - 정상 파일 → 통과
  - `function view.X(a, b)`의 a, b → 모르는 이름이 아님
  - `local s = "end"`와 `--[[ end ]]` → 블록 짝에 영향 없음
  - CRLF → 실패
  - local 200개 → 실패, 195개 → 경고

### Task 4: tools/textwidth.py, tools/svread.py

**Files:** Create both, Test `tests/tools/test_svread.py`

- `textwidth.py`: 임시 폴더의 `textwidth.py`를 그대로 옮긴다.
  - CLI: `python -I tools/textwidth.py ko 12 "글" [--room 310]`이면 폭과 room 대비 %, 90% 판정을 보여 준다.
  - 글꼴 경로는 설정에서 읽는다. 없으면 기본값을 쓴다.
    - ko: `<forever>/Fonts/2002.ttf`
    - en: `<WoW 루트>/_beta_/Fonts/FRIZQT__.ttf`, 그다음 `<forever>/Fonts/FRIZQT__.ttf`
- `svread.py`: 임시 폴더의 `luasv.py`를 옮긴다(`load(path)`). CLI는 `python -I tools/svread.py <파일> [키.키]`이고, 그 값을 JSON처럼 보여 준다.
- 시험: 가짜 SavedVariables 글을 읽어 표, 배열, 문자열 이스케이프, 숫자, true/false가 맞게 나오는지 본다.

### Task 5: tools/run_tests.py

**Files:** Create `tools/run_tests.py`

- `tests/**/test_*.py`를 하나씩 `python -I`로 돌린다(stdin은 DEVNULL).
- 통과와 실패 수를 보여 주고, 실패가 하나라도 있으면 종료 코드 1을 낸다. 실패한 시험은 출력 끝 20줄을 보여 준다.
- 확인: `python -I tools/run_tests.py` → Task 2~4의 시험이 모두 통과한다.

### Task 6: 애드온 가져오기

**Files:** `addons/LootCount|TankAlert|ChatLevel|RetailSync/`, `docs/LootCount/plans/`

- 게임 폴더의 4개를 `addons/`로 복사한다.
- 복사한 파일과 원본의 해시가 모두 같은지 확인한다.
- `addons/LootCount/docs/plans/*`를 `docs/LootCount/plans/`로 옮기고, 빈 `docs` 폴더를 지운다(저장소 안에서만).
- 게임 폴더는 아직 건드리지 않는다.

### Task 7: 전체 검사와 wow_globals.txt 채우기

- `python -I tools/check.py`를 돌린다.
- "모르는 이름"으로 나온 것을 하나씩 본다.
  - 게임 API(예: `C_LootHistory`, `GiveMasterLoot`)면 `wow_globals.txt`에 넣는다.
  - 오타나 진짜 문제면 사용자에게 알리고 고칠지 묻는다.
- 확인: 4개가 모두 OK다(경고는 괜찮다).

### Task 8: tools/privacy_check.py

**Files:** Create `tools/privacy_check.py`, `tools/privacy_allow.txt`, Test `tests/tools/test_privacy.py`

- 이름 목록은 이 PC에서만 만들고 출력하지 않는다.
  - WoW 루트의 `_forever_`, `_retail_`에서 `WTF/Account/*` 폴더 이름(계정)과 `<계정>/<서버>/<캐릭터>` 폴더 이름. 캐릭터 이름은 `-`로 나눈 2글자 이상 조각도 넣는다.
  - LootCountDB: 표 이름이 members인 표의 키, owner, who, by, winner, playerName 값, trades의 name 값
  - TankAlertDB의 log 글: `|cff……이름|r` 안의 이름
  - `.local/private-words.txt`
- 이 이름들에서 아래는 뺀다.
  - `tools/privacy_allow.txt`(공개용 지어낸 이름)
  - `.local/privacy-allow.txt`(흔한 낱말과 겹친 진짜 이름. 공개 파일에 두지 않는다)
- 맞추는 방법: 영어 이름은 단어 경계에서 대소문자를 구분하고, 한글은 그냥 포함 여부로 본다.
- `--staged`면 `git diff --cached --name-only --diff-filter=ACM`의 파일만, `--all`이면 저장소의 모든 텍스트 파일(.git, dist, .local 제외)을 본다.
- 출력은 `파일:줄: 이름`이고, 걸린 것이 있으면 종료 코드 1이다.
- 시험: 가짜 WTF 폴더와 가짜 SavedVariables로 목록을 만들고 아래를 확인한다.
  - 영어 이름이 단어 안에서는 걸리지 않는다(`Arden` ≠ `Gardener`).
  - 한글 이름은 걸린다.
  - 허용 목록은 빠진다.

### Task 9: 실제 이름 바꾸기

- `python -I tools/privacy_check.py --all`로 걸린 곳을 모두 본다.
- 코드 주석, 시험 데이터, 문서의 실제 이름을 지어낸 이름으로 바꾼다. 같은 사람은 늘 같은 가짜 이름으로 바꾼다.
- 가짜 이름은 `tools/privacy_allow.txt`에 적는다. 진짜 이름 목록과 겹치지 않는지도 검사로 확인한다.
- 바꾼 Lua는 `check.py`로 확인한다. 게임 동작은 바뀌지 않아야 한다(주석, 시험용 이름, 문서만 바뀐다).
- 확인: `privacy_check.py --all` → 걸린 것 0, `check.py` → 모두 OK

### Task 10: 모의 시험 옮기기

**Files:** `tests/TankAlert/test_facing.py`, `tests/LootCount/test_*.py`

- 임시 폴더의 모의 중 다음 조건을 모두 맞는 것만 옮긴다.
  - 저장소 밖 파일을 읽지 않는다.
  - 지금 코드와 맞는다.
  - 돌려서 통과한다.
- 각 모의는 실패하면 종료 코드 1을 내게 고친다. 결과 파일 대신 화면에 출력한다.
- 실제 이름은 Task 9의 가짜 이름으로 바꾼다.
- 확인: `python -I tools/run_tests.py` → 모두 통과

### Task 11: 버전, CHANGELOG, tools/package.py

**Files:** Modify 4개 TOC, Create `addons/*/CHANGELOG.md`, `tools/package.py`, Test `tests/tools/test_package.py`

- 각 TOC의 `## Title` 다음에 `## Version: 1.0.0`을 넣는다.
- CHANGELOG.md의 첫 항목은 `## 1.0.0 (2026-11-29)`이다. 저장소로 옮긴 것과 지금 있는 기능을 간단히 적는다.
- `package.py <애드온...|--all>`
  - 먼저 `check.py`를 돌리고, 실패하면 멈춘다.
  - 통과하면 `dist/<이름>-<버전>.zip`을 만든다. 안에는 `<이름>/…`가 들어가고, 점(.)으로 시작하는 파일과 `__pycache__`는 뺀다.
- 시험: 임시 애드온으로 zip을 만들어 목록을 본다. 버전이 없으면 실패하는지도 본다.

### Task 12: tools/link.py, tools/setup.py와 게임 연결

**Files:** Create `tools/link.py`, `tools/setup.py`, Test `tests/tools/test_link.py`

- `link.py`
  - `status`: 애드온마다 정션 → 저장소(정상), 진짜 폴더, 없음, 다른 곳을 가리키는 정션 중 하나를 보여 준다.
  - `unlink <이름>`: `os.path.isjunction`을 확인한 뒤에만 `os.rmdir`로 지운다.
  - `link <이름>`: 진짜 폴더가 있으면 저장소와 다른 파일 수를 알린 뒤 `AddOns_backup_<날짜시각>`으로 옮기고 정션을 만든다(`cmd /c mklink /J`).
- `setup.py`: 설정을 확인하거나 만든 뒤, 애드온마다 `link`, 그리고 `git config core.hooksPath tools/githooks`를 한다.
- 시험: 임시 폴더에서 아래를 확인한다.
  - 정션을 만들고, 그것을 통해 파일이 보인다.
  - unlink 뒤에도 대상 파일이 남는다.
  - 진짜 폴더는 백업으로 옮겨진다.
- 게임 연결: 게임이 켜져 있으면 사용자에게 지금 할지 묻는다. 한 뒤에는 `link.py status`로 확인하고 사용자에게 `/reload`를 부탁한다.

### Task 13: Claude 하네스와 git 훅

**Files:** Create `CLAUDE.md`, `docs/forever-api.md`, `.claude/settings.json`, `tools/hooks/after_edit.py`, `.claude/skills/release/SKILL.md`, `tools/githooks/pre-commit`, Test `tests/tools/test_after_edit.py`

- `after_edit.py`
  - stdin JSON의 `tool_input.file_path`가 `addons/<이름>/` 아래의 .lua, .toc, .xml이면 그 애드온만 검사한다.
  - 실패하면 내용을 stderr에 쓰고 종료 코드 2를 낸다. 그 밖에는 0이다.
- `settings.json`: PostToolUse, matcher `Edit|Write|MultiEdit`, 명령 `python -I "$CLAUDE_PROJECT_DIR/tools/hooks/after_edit.py"`, timeout 30
- `pre-commit`(sh): `python -I tools/privacy_check.py --staged && python -I tools/check.py`
- CLAUDE.md: 설계의 "관리 규칙"을 따른다.
- forever-api.md: 메모의 포에버 API 사실 중 이름 없는 것만 옮기고, 확인된 것과 추정을 나눈다.
- 시험: 가짜 JSON을 stdin에 넣어 돌린다.
  - 저장소 밖 파일이면 0
  - 문제 있는 임시 애드온 파일이면 2

### Task 14: README.md

- 한국어로 짧게 쓰고 영어 요약을 붙인다.
- 들어갈 것: 애드온 4개 소개(무엇을 하는지, 명령어), 설치(zip 또는 저장소 + setup.py), 개발 방법(CLAUDE.md 참조), 함께 넣은 라이브러리(LibStub, CallbackHandler-1.0, LibDataBroker-1.1, LibDBIcon-1.0)와 그 만든 사람

### Task 15: 마무리 확인

- `check.py`, `run_tests.py`, `privacy_check.py --all`, `package.py --all`, `link.py status`를 모두 돌린다.
- `git status`로 커밋할 파일 목록을 본다. `.local`, `dist`, WTF가 빠졌는지 확인한다.
- 메모를 고친다: 원본이 저장소로 바뀐 것과 도구 위치
- 사용자에게 할 일을 묻는다: 커밋할지(사용자 이름과 noreply 이메일), 게임에서 `/reload`로 확인할 것
