# reya-wow-addons 관리 규칙

WoW Forever용으로 직접 만든 애드온 저장소다. WoW Forever는 클래식 직업을 현대 엔진에 올린 버전이고, 클라이언트는 한국어(koKR)다.

- 이 저장소는 **공개**다(github.com/rireya/reya-wow-addons).
- 사용자와는 한국어로 이야기한다.
- 규칙과 지식은 이 파일과 `docs/`에 둔다. Claude 메모는 작업 폴더마다 따로라서 여기서는 보이지 않을 수 있다.

## 애드온

| 폴더 | 게임에 보이는 이름 | 명령어 | 저장 변수 |
|---|---|---|---|
| LootCount | Loot Ledger | `/득`, `/lootledger`, `/lootcount` | LootCountDB |
| TankAlert | TankAlert | `/tankalert` | TankAlertDB |
| ChatLevel | ChatLevel | `/chatlevel` | ChatLevelDB |
| RetailSync | RetailSync | `/retailsync` | RetailSyncDB, RetailSyncCharDB |
| DeathLog | Death Log | `/죽음`, `/deathlog` | DeathLogDB |

폴더 이름과 저장 변수 이름은 **절대 바꾸지 않는다**. 바꾸면 저장된 데이터, 키 설정, RetailSync 되돌리기 기록이 끊긴다. 보이는 이름은 TOC `## Title`과 코드의 TITLE로 바꾼다.

## 구조

```
addons/<폴더>/    게임에 들어가는 파일만 둔다. 이곳이 원본이다.
                 게임의 _forever_\Interface\AddOns\<폴더>는 여기를 가리키는 정션이다.
docs/            설계(docs/plans, docs/<폴더>/plans)와 포에버 API 지식(docs/forever-api.md)
tests/           Python 모의 시험(tests/<폴더>/)과 도구 시험(tests/tools/)
tools/           검사, 연결, 묶기 도구 (Python 3.12 이상, 표준 라이브러리만)
.claude/         Lua를 고치면 검사가 도는 훅, /release 기술
.local/          커밋하지 않는다: config.json(게임 경로), private-words.txt, privacy-allow.txt
dist/            커밋하지 않는다: package.py가 만든 zip
```

- 저장소 파일을 고치면 게임에서 `/reload`만 하면 들어간다. 게임 폴더 경로로 고쳐도 같은 파일이다.
- 설계 문서와 시험은 애드온 폴더 밖에 둔다.

## 일하는 순서

1. 큰 기능은 설계부터 한다. 사용자에게 안을 보이고 고르게 한 뒤 `docs/plans/` 또는 `docs/<폴더>/plans/`에 남긴다.
2. 고친다. 아래 "편집할 때"를 따른다.
3. 검사한다: `python -I tools/check.py`. Claude 훅이 Edit와 Write 뒤에 자동으로 돌리지만, Python 스크립트로 고쳤으면 직접 돌린다.
4. 동작이 바뀌었으면 `tests/<폴더>/`에 모의 시험을 더하거나 고친 뒤 `python -I tools/run_tests.py`를 돌린다.
5. 게임 확인은 사용자가 한다. 무엇을 어떻게 볼지 짧게 알려 준다(`/reload`, 명령어, 봐야 할 것).
6. 게임에서 확인하지 않은 것은 **확인하지 않았다고 말한다**. "될 것"과 "됐다"를 섞지 않는다.
7. 내보낼 때는 `/release <폴더>`를 쓴다. 버전, CHANGELOG, 검사, zip을 차례로 한다.
8. 커밋은 사용자가 말할 때만 한다(아래 "커밋").

## 도구

| 명령 | 하는 일 |
|---|---|
| `python -I tools/check.py [폴더...]` | TOC, Lua 블록 짝, 모르는 전역 이름, 맨 바깥 local 수(190 경고, 200 실패), CRLF |
| `python -I tools/run_tests.py` | tests/의 모든 시험 |
| `python -I tools/privacy_check.py [--staged\|--all]` | 실제 이름(파티원, 내 캐릭터, 계정) 검사 |
| `python -I tools/textwidth.py ko 12 "글" --room 310` | 글자 폭과 칸 대비 % (90% 아래면 안전) |
| `python -I tools/svread.py <SavedVariables 파일> [키.키]` | 저장 파일 읽기(읽기만 한다) |
| `python -I tools/package.py <폴더\|--all>` | 검사 뒤 `dist/<폴더>-<버전>.zip` |
| `python -I tools/link.py status\|link\|unlink` | 게임 연결 상태, 잇기, 정션 지우기 |
| `python -I tools/setup.py [--forever "<경로>"]` | 새 컴퓨터에서 한 번: 설정, 연결, git 훅 |

- 이 PC에는 Lua 실행기가 없다. check.py는 진짜 문법 검사가 아니라 블록 짝과 이름만 본다.
- 모르는 이름이 진짜 게임 API면 `tools/wow_globals.txt`에 넣는다. 오타인지 먼저 확인한다.

## 애드온 규칙

- **이름**: 보이는 이름은 평범한 영어다. REYA 같은 접두사를 다시 붙이지 않는다. `## Category`는 기능에 맞게 고른다(Loot, Combat, Chat, User Interface).
- **두 언어**
  - 게임 글은 모두 EN/KO 표에 둔다. 기본은 영어이고, koKR이면 한국어다: `local L = setmetatable(GetLocale() == "koKR" and KO or {}, { __index = EN })`
  - TOC에는 `## Notes`(영어)와 `## Notes-koKR`(한국어)를 둔다.
- **줄바꿈**: 여러 줄 글은 손으로 끊는다(`\n`). 자동 줄바꿈에 기대지 않는다.
- **글 폭**
  - 게임은 textwidth.py 값보다 몇 % 넓게 그린다(EllesmereUI 배율 0.711에서 글자별 반올림으로 보인다).
  - 재어서 칸의 90% 아래로 둔다. 307/310px인 줄이 게임에서 잘린 적이 있다.
  - 줄이 길면 글자를 줄이기 전에 중복된 내용부터 덜어낸다.
- **채팅 공지**
  - 첫 줄은 결과만 쓰고, 다음 줄부터 자세한 내용을 쓴다.
  - 묶음은 " · "로, 목록은 ", "로 나눈다. 이름은 짧은 이름(첫 단어)을 쓴다.
  - 득 수에는 단위를 붙이고, 0은 "무득"이라 쓴다.
  - 공지는 전투 중에 보내지 않는다.
- **설정 화면**: 설정 > 애드온에 페이지를 둔다(`Settings.RegisterCanvasLayoutCategory` + `RegisterAddOnCategory`). 화면에 무언가 띄우는 버튼은 전투 중에 거부한다. 그 밖에는 설정 창을 닫고 다음 프레임에 연다.

## Lua와 포에버

- 한 함수에 local은 200개까지다(파일 본문도 함수 하나다). LootCount.lua는 170개쯤이라, 새 함수는 `view` 같은 표의 필드로 만든다.
- 12.0부터 많은 값이 숨김 값(secret)이다. 비교, 계산, 글 잇기 전에 `issecretvalue(v)`를 본다. 숨김 값은 `SetFormattedText` 같은 세터에 그대로 넘기면 보이기는 한다.
- 포에버에서 애드온이 읽을 수 있는 것과 없는 것은 `docs/forever-api.md`에 있다. 새 기능을 약속하기 전에 먼저 보고, 확인되지 않은 것은 읽힌 횟수를 세는 줄을 같이 넣어 게임에서 확인한다.
- 남의 애드온은 이 저장소에 넣지 않는다. `addons/LootCount/Libs`의 라이브러리 4개만 예외다(README 참조).

## 편집할 때

- 파일은 Claude의 Edit와 Write 도구로 고친다. 둘 다 LF로 쓴다.
- 여러 곳을 한꺼번에 바꾸는 Python 스크립트를 쓸 때:
  - 스크립트 파일은 **Write 도구로 만든다**. Bash heredoc은 역슬래시를 하나 떨군다(`\\n`이 `\n`이 된다).
  - 바꿀 글이 정확히 한 번씩 있는지 센다. 아니면 아무것도 쓰지 않고 멈춘다.
  - `newline=""`나 바이트로 써서 LF를 지킨다. `write_text`는 Windows에서 CRLF로 쓴다.
  - `re.sub`의 바꿀 글에 `\n`이 들어가면 함수로 준다. 글로 주면 진짜 줄바꿈이 된다.
  - 다 바꾼 뒤 `check.py`를 돌린다(훅이 보지 못한다).
- Python은 `python -I <파일> < /dev/null`로 돌린다. `python -`나 heredoc을 python에 넘기면 이 PC에서는 REPL이 열려 멈춘다.
- 일회용 스크립트는 `.local/`이나 Claude 임시 폴더에 둔다. 저장소에 남길 도구만 `tools/`에 둔다.

## 저장 데이터

- WTF와 SavedVariables는 **읽기만 한다**. 절대 고치지 않는다. 고칠 일이 있으면 애드온 코드가 다음 로드 때 바꾸게 한다(예: 한 번만 도는 정리 + 플래그).
- 저장 파일은 `tools/svread.py`로 읽는다. 게임이 로그아웃하거나 `/reload`할 때 쓰므로, 방금 한 일은 그 뒤에 보인다.
- 애드온 오류는 BugSack이 숨긴다. 채팅 입력창에 명령어가 남아 있으면 슬래시 처리 중에 오류가 난 것이다. `/reload` 뒤 `!BugGrabber.lua` 저장 파일에서 message, stack, locals를 읽는다.

## 공개 저장소

- 실제 사람 이름(파티원, 길드원), 내 캐릭터 이름, 계정 이름, 이메일을 코드, 시험, 문서, 커밋 메시지에 넣지 않는다.
- 예시와 시험에는 지어낸 이름을 쓴다(`tools/privacy_allow.txt`에 적힌 것).
- `privacy_check.py`는 이 PC의 저장 파일에서 이름 목록을 그때그때 만든다. 목록은 저장소에 쓰지 않는다.
- 커밋 전 훅이 `--staged`로 자동 검사한다. 흔한 낱말과 겹친 진짜 이름은 `.local/privacy-allow.txt`에 적는다.
- 남의 애드온을 고친 것(예: 다른 애드온의 한국어 번역 수정)은 라이선스 문제가 될 수 있어 올리지 않는다.

## 게임 연결

- 게임의 `Interface\AddOns\<폴더>`는 저장소를 가리키는 정션이다.
- 정션을 지울 때는 `python -I tools/link.py unlink <폴더>`만 쓴다. 탐색기 삭제, `rm -r`, `Remove-Item -Recurse`는 저장소 파일까지 지울 수 있다.
- 새 컴퓨터(노트북 등)에서는 저장소를 받은 뒤 `python -I tools/setup.py --forever "<포에버 폴더>"`를 돌린다. 원래 있던 애드온 폴더는 `Interface\AddOns_backup_<날짜시각>`로 옮겨진다.
- 새 애드온은 `addons/<새 폴더>/`에 만들고 `python -I tools/link.py link <새 폴더>`로 잇는다.

## 커밋

- 사용자가 말할 때만 커밋하고, push도 따로 확인받는다.
- 메시지는 `<폴더>: <무엇을 왜>`(한국어)이고, 애드온마다 나눠 커밋한다. 도구와 문서는 `tools: …`, `docs: …`로 쓴다.
- 공개 저장소라 커밋 이메일은 깃허브 noreply 주소를 쓴다.
- 커밋 전 훅(이름 검사, check.py)이 실패하면 고친 뒤 다시 한다. `--no-verify`로 건너뛰지 않는다.
- 게임에서 보이는 것이 바뀌면 TOC 버전과 CHANGELOG를 올린다(`/release`).
