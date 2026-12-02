---
name: release
description: Release one addon from addons/ — bump its TOC version, add a CHANGELOG entry, run check.py, the tests and the name check, then build dist/<Addon>-<version>.zip. Use when the user asks to release, 배포, 내보내기, 버전 올리기 or make a zip for an addon. Does not commit or upload.
---

# 애드온 내보내기: `/release <애드온>`

애드온 폴더 이름(LootCount, TankAlert, ChatLevel, RetailSync, DeathLog)을 받는다. 없으면 어느 애드온인지 묻는다.

1. **바뀐 것 보기**: `git log --oneline -- addons/<애드온>`과 `git diff`로 지난 버전 뒤에 바뀐 것을 모은다. `addons/<애드온>/CHANGELOG.md`의 맨 위 항목이 지난 버전이다.
2. **버전 정하기**: 아래 기준으로 제안하고 사용자에게 확인한다.
   - 고침만 있으면 x.y.Z+1
   - 기능이 늘면 x.Y+1.0
   - 크게 바뀌거나 저장 데이터 형식이 바뀌면 X+1.0.0
3. **버전 줄과 CHANGELOG**
   - TOC의 `## Version:` 줄을 바꾼다.
   - CHANGELOG.md 맨 위에 `## <버전> (YYYY-MM-DD)` 항목을 쓴다. 사용자가 게임에서 보는 말로 쓰고, 게임에서 아직 확인하지 않은 것은 그렇다고 적는다.
4. **검사**: 셋 중 하나라도 실패하면 멈추고, 무엇이 실패했는지 그대로 알린다.
   - `python -I tools/check.py <애드온> < /dev/null`
   - `python -I tools/run_tests.py < /dev/null`
   - `python -I tools/privacy_check.py --all < /dev/null`
5. **zip**: `python -I tools/package.py <애드온> < /dev/null`를 돌리면 `dist/<애드온>-<버전>.zip`이 생긴다.
6. **마무리**
   - 커밋하지 않는다. 바뀐 파일과 zip 경로를 알리고, 커밋할지 묻는다.
   - 커밋 메시지는 `<애드온>: <버전> 내보내기`이다.
   - 깃허브 릴리스에 zip을 올리는 일은 사용자가 한다.
