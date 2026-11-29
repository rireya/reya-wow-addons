# WoW Forever에서 애드온이 읽을 수 있는 것

새 기능을 약속하기 전에 이 표부터 본다. 표시는 세 가지다.

- **확인**: 게임에서 보거나 저장 파일로 센 것
- **코드**: 다른 애드온의 코드나 주석에서 읽은 것. 게임에서 직접 보지는 않았다
- **모름**: 아직 모르는 것

확인되지 않은 것을 쓸 때는 읽힌 횟수를 세는 줄(예: TankAlertDB.reads)을 같이 넣어, 게임 한 판 뒤에 저장 파일로 확인한다.

## 클라이언트

- 인터페이스 번호는 16001이고, 클래식 직업(전사와 도적만 마나 없음)이다. 엔진은 현대 엔진(12.x 계열)이라 숨김 값(secret)과 `issecretvalue`가 있다. (확인)
- 한국어 클라이언트 글꼴은 `Fonts\2002.ttf`다. EllesmereUI UI 배율 0.711에서 글이 재어 본 값보다 몇 % 넓게 그려진다. (확인)
- 설정 > 애드온에 보이려면 `Settings.RegisterCanvasLayoutCategory`와 `Settings.RegisterAddOnCategory`가 필요하다. (확인)

## 전투와 위협

| 무엇 | 상태 |
|---|---|
| 전투 기록 `COMBAT_LOG_EVENT_UNFILTERED` | **막힘**. 등록하면 ADDON_ACTION_FORBIDDEN이다. 누가 누구를 쳤는지, 쳐냄과 막기를 알 수 없다 (코드: Attune, DBM) |
| `UnitThreatSituation(파티 토큰)` | 읽힘 (확인: 던전에서 수십만 번 읽어 숨김 0) |
| `UnitDetailedThreatSituation(파티 토큰, "target")` | 읽힘. 대상 위협과 isTanking (확인) |
| 이름표 유닛(nameplateN)의 위협 | 숨김 값. 표시에만 쓸 수 있다 (코드: EllesmereUI) |
| `UNIT_SPELLCAST_SUCCEEDED`의 spellID | 읽힘 (확인) |
| 버프 | 숨김일 수 있다. 정의의 격노는 전투 중에 못 읽는다 (확인) |
| `PLAYER_SWING(duration, swingType)`, `C_SwingTimer`, `PLAYER_SWING_RANGE_UPDATE` | 포에버 전용 평타 신호 (코드: EllesmereUI) |
| `UI_ERROR_MESSAGE`(오류 종류, 글), `GetGameMessageInfo` | 읽힘 (코드: EllesmereUI가 종류 이름을 모두 읽는다). 방향 오류를 읽는지는 **모름**: TankAlert 대상 방향 경보가 세고 있다 |
| 내장 피해 미터 `C_DamageMeter`와 죽음 기록 `C_DeathRecap.GetRecapEvents` | 있다 (코드: EllesmereUI 피해 미터의 포에버 전용 처리) |
| ↳ 피해 미터의 죽음 항목 | 내 항목의 `isLocalPlayer`는 숨김이 아니다. 전투 중에는 이름, sourceGUID, deathTimeSeconds가 숨김이다 |
| ↳ 죽음 기록의 칸 | EllesmereUI는 spellName, spellId, amount, overkill, event, currentHP, timestamp를 쓴다. 때린 사람 이름 칸이 있는지는 **모름**: Death Log가 세고 있다 |
| 적 플레이어의 이름, 길드, 그 사람이 나를 대상으로 잡았는지 | 바깥 필드에서는 **모름**: Death Log가 세고 있다. 인스턴스 PvP에서는 숨김 (코드: EllesmereUI) |
| `UnitPosition` | 인스턴스 안에서는 숨겨진다 (코드: ForeverDungeonRoutes) |
| 몹(NPC) 위치 | 읽을 수 없다. 앞뒤 판단이 안 된다 |

## 파티와 이름

- 이름은 "이름 성" 두 단어다. 채팅 작성자, 길드 목록, 전리품 줄은 띄어 쓴다. (확인)
- `UnitName(unit)`은 성을 두 번째 값으로 돌려준다. `name .. "-" .. realm`처럼 붙이면 "이름-성"이 된다. (확인)
- 출처마다 구분자가 다르므로, 이름을 맞출 때는 구분자를 하나로 통일한다.
- WTF 캐릭터 폴더 이름은 "이름-성"이다.
- 던전 안에서는 파티원 마나(`UnitPowerPercent`)가 전투 밖에서도 숨김 값이다. 그래서 `SetFormattedText("%d%%", UnitPowerPercent(unit, 0, true, CurveConstants.ScaleTo100))`와 색 곡선(`C_CurveUtil`)으로 보여 준다. (확인)

## 전리품과 주사위

- 던전 안에서도 전리품 채팅 줄은 읽힌다. (확인)
- `LOOT_ROLL_*` 글은 모두 `|HlootHistory:%d|h[…]|h: `로 시작한다. 그 번호가 첫 서식 인수라서, 맞출 때 건너뛰고 시험 줄을 만들 때 넣어야 한다. (확인: BugGrabber)
- 한국어 내 줄 형식은 템 링크로 시작할 수 있다. 링크 캡처는 `|c`나 `|H`로 시작할 때만 받는다. (확인)
- 드롭 기록: `LOOT_HISTORY_UPDATE_DROP`과 `C_LootHistory.GetSortedInfoForDrop`(rollInfos, winner, allPassed). (코드)
- `LOOT_ROLLS_COMPLETE`는 믿을 수 없다. (코드: LootRollTracker)
- `GiveMasterLoot`, `GetMasterLootCandidate`, `C_PartyInfo.GetLootMethod`는 함수로 있다. (확인) 애드온에서 막혀 있는지는 **모름**.
- `/주사위` 결과(`RANDOM_ROLL_RESULT`)가 인스턴스 안에서 숨김인지는 **모름**.

## 거래

- 이벤트는 `TRADE_SHOW`, `TRADE_ACCEPT_UPDATE`, `TRADE_CLOSED`(두 번 온다), `UI_INFO_MESSAGE`의 ERR_TRADE_COMPLETE(닫힘 뒤에 온다), `UI_ERROR_MESSAGE`의 가방이 가득 참 오류다. (코드 + Loot Ledger 시험)
- 실제 거래에서 거래 기록이 남는지는 **모름**.

## 지도와 그 밖

- 미니맵 툴팁 `C_TooltipInfo.GetMinimapMouseover`는 실제 마우스만 따라간다(빌드 70862부터). (코드: Lueur)
