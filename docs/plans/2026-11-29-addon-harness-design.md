# 애드온 저장소와 하네스 설계

2026-11-29 사용자가 이 설계를 "이대로 진행"으로 확정했다.

## 왜

- 직접 만든 애드온 4개가 포에버 게임 폴더(`_forever_\Interface\AddOns`)에만 있었다. Loot Ledger(폴더 LootCount), TankAlert, ChatLevel, RetailSync다. 바뀐 기록이 남지 않았다.
- 검사 도구와 모의 시험은 Claude의 임시 폴더 여러 곳에 흩어져 있었다. 임시 폴더는 재부팅이나 정리 때 지워질 수 있다.
- 규칙은 Claude 메모에만 있었다. 메모는 작업 폴더마다 따로라서, 이 저장소에서 새 대화를 열면 보이지 않는다. 그래서 규칙과 포에버 API 지식을 저장소 문서로 옮긴다.
- 저장소: https://github.com/rireya/reya-wow-addons (공개)

## 사용자가 정한 것

| 물음 | 답 |
|---|---|
| 게임과 잇는 방법 | 저장소가 원본이고, 게임 AddOns 폴더에는 정션 연결만 둔다 |
| 하네스에 넣을 것 | 검사 도구, Claude 자동 검사, 모의 시험, 배포 zip을 모두 넣는다 |
| 공개 여부 | 공개한다. 첫 커밋 전에 실제 이름을 지어낸 이름으로 바꾼다 |

## 구조

```
reya-wow-addons/
├─ addons/            게임에 들어가는 파일만 둔다. 게임 AddOns 폴더의 정션이 여기를 가리킨다
│  ├─ LootCount/  TankAlert/  ChatLevel/  RetailSync/
│  └─ (각 폴더에 CHANGELOG.md)
├─ docs/
│  ├─ plans/          저장소 전체 설계 (이 문서)
│  ├─ forever-api.md  포에버에서 애드온이 읽을 수 있는 것과 없는 것 (이름 없는 공개용)
│  └─ LootCount/plans/  LootCount 폴더 안에 있던 설계 문서 3개
├─ tests/<애드온>/test_*.py   Python 모의 시험
├─ tools/             검사, 연결, 묶기 도구 (Python 3, 표준 라이브러리만 쓴다)
├─ .claude/           Claude 자동 검사 훅, /release 기술
├─ .local/            커밋하지 않는다: 게임 경로 설정, 개인 단어 목록
├─ dist/              커밋하지 않는다: 만든 zip
├─ CLAUDE.md          관리 규칙 (한국어, Claude가 대화마다 읽는다)
└─ README.md          애드온 소개, 설치, 개발 방법
```

- 애드온 폴더 이름과 SavedVariables 이름은 그대로 둔다. 바꾸면 저장된 데이터와 키 설정이 끊긴다.
- 설계 문서와 시험은 애드온 폴더 밖에 둔다. 애드온 폴더에는 게임에 들어가는 파일만 남긴다.

## 게임 연결

`tools/setup.py`는 컴퓨터마다 한 번 돌린다.

1. 게임 경로를 `.local/config.json`에서 읽는다. 없으면 기본값 `R:\Blizzard\World of Warcraft\_forever_`이 있는지 보고 적어 둔다. 노트북은 경로만 다르게 적으면 된다.
2. `addons/`의 애드온마다 게임의 `Interface\AddOns\<이름>`을 본다.
   - 이미 저장소를 가리키는 정션이면 그대로 둔다.
   - 진짜 폴더가 있으면 저장소와 다른 파일 수를 알려 준다. 그다음 폴더를 `Interface\AddOns_backup_<날짜시각>\`로 옮기고 정션을 만든다. 지우는 일은 없다.
   - 아무것도 없으면 정션만 만든다.
3. git 훅 폴더를 `tools/githooks`로 정한다(`core.hooksPath`).

`tools/link.py`의 명령은 둘이다.

- `status`: 연결 상태를 본다.
- `unlink <이름>`: 정션만 지운다. 정션이 맞는지 확인한 뒤 `os.rmdir`로 지운다.
- 정션을 일반 폴더처럼 통째로 지우면 저장소 파일까지 지워질 수 있다. 그래서 규칙으로 막는다.

R:와 C:는 둘 다 로컬 NTFS라서 드라이브를 넘는 정션이 된다(2026-11-29 확인).

## 검사 도구

`tools/check.py [애드온...]`는 이름을 주지 않으면 모든 애드온을 본다.

- TOC
  - 목록의 파일이 실제로 있는지 본다.
  - `## Interface`, `## Title`, `## Version`, `## Notes`, `## Notes-koKR`, `## Category`가 있는지 본다.
- Lua (Libs 폴더의 남의 라이브러리는 블록 짝만 본다)
  - 블록 짝을 본다. function, do, then, repeat이 end, until과 맞아야 한다.
  - 모르는 전역 이름을 찾는다. 오타를 잡으려는 것이다. 아는 이름은 `tools/wow_globals.txt`, TOC의 SavedVariables, 애드온이 스스로 만든 전역(SLASH_*, BINDING_* 등)이다.
  - 맨 바깥 local 수를 센다. Lua 5.1은 한 함수에 200개까지라서 190개부터 경고하고 200개면 실패다.
  - CRLF 줄바꿈이면 실패다.
- 실패가 있으면 종료 코드 1을 낸다.
- 이 PC에는 Lua 실행기가 없어서 진짜 문법 검사(luac -p)는 하지 않는다. Lua 5.1을 받을지는 나중에 따로 묻는다.

그 밖의 도구:

- `tools/textwidth.py`: 글자 폭을 잰다. 한국어는 2002.ttf, 영어는 FRIZQT__.ttf이고, 글꼴 경로는 설정에서 읽는다. 게임에서는 몇 % 넓게 그려지므로 90% 아래면 안전으로 본다.
- `tools/svread.py`: SavedVariables 파일을 읽어 Python 값으로 바꾼다. 읽기만 한다.

## Claude 자동 검사

- `.claude/settings.json`에 PostToolUse 훅을 건다. Edit, Write, MultiEdit 뒤에 `tools/hooks/after_edit.py`가 돈다.
  - 고친 파일이 `addons/<이름>/` 아래의 .lua, .toc, .xml이면 그 애드온만 `check.py`로 본다.
  - 실패하면 종료 코드 2와 함께 내용을 Claude에게 돌려준다.
- 권한 허용 규칙(묻지 않고 실행)은 넣지 않는다. 필요하면 사용자가 직접 넣는다.
- Python 스크립트로 고친 파일은 훅이 보지 못한다. 그래서 규칙에 "고친 뒤 check.py"를 적는다.
- `.claude/skills/release/SKILL.md`는 `/release <애드온>`으로 쓴다. 버전을 올리고, CHANGELOG를 쓰고, 검사와 시험을 돌리고, 이름 검사를 하고, zip을 만든다. 커밋은 하지 않고 묻는다.

## 모의 시험

- `tests/<애드온>/test_*.py`에 둔다. 저장소 밖 파일을 읽지 않고, 지어낸 이름만 쓴다.
- 실패하면 종료 코드 1을 낸다.
- `tools/run_tests.py`가 모두 돌리고 결과를 모아 보여 준다.
- 임시 폴더의 모의 중에서 다음 조건을 모두 맞는 것만 옮긴다.
  - 실제 저장 파일 없이 돈다.
  - 지금 코드와 맞는다.
- 실제 저장 파일을 읽는 모의는 공개 저장소라서 넣지 않는다.

## 공개 저장소 대비

- 첫 커밋 전에 코드와 문서의 실제 이름을 지어낸 이름으로 바꾼다. 2026-11-29에 찾은 이름은 파티원 다섯 명과 내 캐릭터 하나다. 무슨 이름인지는 이 문서에 적지 않는다.
- `tools/privacy_check.py [--staged | --all]`가 실제 이름이 들어 있는지 검사한다.
  - 이름 목록은 이 PC에서 만든다.
    - WTF 계정 폴더 이름과 캐릭터 폴더 이름
    - LootCountDB의 함께 파티한 사람
    - TankAlertDB 기록에 나온 이름
    - `.local/private-words.txt`
  - 목록은 저장소에 쓰지 않는다.
  - 지어낸 이름이 우연히 걸리면 `tools/privacy_allow.txt`에 적어 넘긴다.
- `tools/githooks/pre-commit`은 커밋할 파일로 이름 검사와 `check.py`를 돌린다.
- `.gitignore`로 WTF, SavedVariables, `.local/`, `dist/`가 들어가지 않게 한다.
- `.gitattributes`로 텍스트 파일을 LF로 둔다. 노트북에서 받을 때 CRLF로 바뀌지 않게 하려는 것이다.

## 버전과 zip

- TOC마다 `## Version: 1.0.0`을 넣는다. 저장소로 옮긴 날이 1.0.0이다.
- 게임에서 보이는 것이 바뀌면 버전을 올리고 `CHANGELOG.md`에 적는다.
- `tools/package.py <애드온|--all>`은 먼저 `check.py`를 통과해야 한다.
  - 통과하면 `dist/<애드온>-<버전>.zip`을 만든다. zip 안에는 `<애드온>/` 폴더가 들어간다.
- 깃허브 릴리스에 올리는 일은 사람이 한다.

## 관리 규칙 (CLAUDE.md)

지금까지 메모에 있던 규칙을 모은다.

- 애드온 규칙
  - 영어 이름을 쓰고, 기능에 맞는 Category를 붙인다.
  - 글은 EN/KO 표에 두고, 영어가 기본, koKR이면 한국어다.
  - 줄은 손으로 바꾼다.
  - 글 폭은 90% 아래로 둔다. 길면 중복된 내용부터 덜어낸다.
  - 채팅 공지 형식을 따른다.
- Lua와 포에버 규칙
  - 지역 변수 200개 제한
  - issecretvalue로 숨김 값 확인
  - 못 읽는 것과 읽는 것은 docs/forever-api.md에 적는다.
- 작업 규칙
  - 저장 파일은 읽기만 한다.
  - 이름을 바꾸지 않는다.
  - 고친 뒤 검사와 시험을 돌린다.
  - 게임에서 안 본 것은 안 봤다고 말한다.
  - 편집 스크립트는 Write 도구로 만든다. Bash heredoc은 역슬래시를 떨군다.
  - `python -`를 쓰지 않는다.
- 커밋 규칙
  - 사용자가 말할 때만 커밋한다.
  - 애드온별로 나눠 커밋한다. 메시지는 `<애드온>: 요약`이다.
  - 이름 검사를 통과해야 한다.
  - 공개 저장소라 이메일은 깃허브 noreply로 한다.
- 남의 애드온 수정(SszorakMapArrow, NpcAbilities 한글)은 넣지 않는다. 라이선스 문제가 될 수 있다.

## 넣지 않는 것

- 남의 애드온과 그 수정
- 깃허브 자동 업로드, 릴리스 자동화, CurseForge 배포
- 권한 허용 규칙

## 순서

1. 이 설계 문서와 작업 계획을 쓴다.
2. 뼈대, 규칙 문서, 도구를 만든다.
3. 게임 폴더의 애드온 4개를 저장소로 복사한다. 그다음 실제 이름을 바꾸고 버전과 CHANGELOG를 넣는다.
4. 게임 폴더를 저장소에 연결한다. 원래 폴더는 백업한다.
5. 검사, 시험, 이름 검사, zip을 모두 돌린다.

커밋은 마지막에 사용자에게 묻는다. 이 저장소에는 git 사용자 이름이 설정되어 있지 않다.

## 게임에서 확인할 것 (사용자)

- 연결 뒤 `/reload` 하면 애드온 4개가 모두 켜지는지
- BugSack에 새 오류가 없는지
