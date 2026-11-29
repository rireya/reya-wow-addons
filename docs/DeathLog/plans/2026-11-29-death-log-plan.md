# Death Log 0.1.0 구현 계획

> **For Claude:** 실행은 이 세션에서 바로 한다(사용자: "이대로 진행"). 커밋과 push는 묻고 한다.
> 이 세션은 저장소 밖(리테일 폴더)에서 시작해서 Claude 훅이 돌지 않는다. 고칠 때마다 `python -I tools/check.py DeathLog`를 직접 돌린다.

**Goal:** 죽을 때 근처 적 플레이어와 마지막 공격을 저장하고 채팅에 두 줄로 알리는 Death Log 0.1.0. 무엇이 읽히는지 세는 확인 줄을 포함한다.

**Architecture:** Lua 파일 하나(`addons/DeathLog/DeathLog.lua`). 동작은 Python 모의(`tests/DeathLog/test_death_log.py`)로 확인하는데, 같은 이름의 함수로 같은 갈래를 흉내 낸다. 시험 대상은 적 고르기와 순서, 채팅 줄, 죽음 기록 고르기다.

**Tech Stack:** WoW Forever Lua(인터페이스 16001), `C_DamageMeter`, `C_DeathRecap`, `C_NamePlate`, Python 3 모의

---

### Task 1: 모의 시험 먼저

- **파일:** `tests/DeathLog/test_death_log.py`
- 다음 함수를 Python으로 흉내 내고 기대값을 적는다.
  - `SnapshotEnemies`: 60초 창, 최대 10명, 순서
  - `EnemyLabel`: 레벨 ??, 길드, 나를 노림
  - `NearLine`: 3명과 "외 N명"
  - `HitText`: 기술 이름, 근접, 쉼표, 때린 사람
  - `ShouldAnnounce`: 적이 있거나 Player- GUID일 때
  - `PickRecapID`: 내 항목, 가장 큰 ID, 지난번 ID 건너뜀, 숨김 건너뜀
- 결과: `python -I tools/run_tests.py tests/DeathLog`가 통과한다(모의 안의 기대값끼리 맞는지 본다).

### Task 2: 애드온

- **파일:** `addons/DeathLog/DeathLog.toc`, `DeathLog.lua`, `CHANGELOG.md`
- 설계 문서의 동작을 그대로 만든다. EN/KO 글, 설정 페이지, `/죽음`, `/deathlog`
- `tools/wow_globals.txt`에 새로 쓰는 API를 넣는다.
- 결과: `python -I tools/check.py DeathLog`가 OK이고, Lua 함수 이름과 갈래가 모의와 같다(눈으로 맞춰 본다).

### Task 3: 이름 검사가 DeathLogDB도 보게

- **파일:** `tools/privacy_check.py`, `tests/tools/test_privacy.py`
- `*/SavedVariables/DeathLog.lua`의 enemies에서 name과 surname을, hits에서 sourceName을 이름 목록에 넣는다.
- 결과: 시험이 통과한다.

### Task 4: 연결, 문서, 마무리

- `python -I tools/link.py link DeathLog`로 연결한다. 게임 폴더에 없으니 정션만 만든다.
- README와 CLAUDE.md 애드온 표에 Death Log를 넣는다.
- 확인 명령: `check.py`, `run_tests.py`, `privacy_check.py --all`, `package.py DeathLog`
- 메모를 고친다. 커밋할지는 사용자에게 묻는다.
