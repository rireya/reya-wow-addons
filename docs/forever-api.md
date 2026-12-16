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
- 소리 `SOUNDKIT.UI_RAID_BOSS_WHISPER_WARNING`(37666)은 포에버의 SoundKit 표에서 음량 1%로 나와 들리지 않는다
  (코드: Polestar Rares.lua 주석, #3158). TankAlert 도발 실패를 `/tankalert test`로 띄웠을 때 글자만 나오고
  소리가 나지 않았다(확인, 2026-12-15). 또 DBM은 "보스 감정 표현 숨기기"(HideBossEmoteFrame2)가 켜져 있으면
  보스 전투 동안 그 소리 파일(876098)과 `RAID_BOSS_EMOTE_WARNING`(567394)을 끈다(코드: DBM-Core). 이 사용자는
  켜 두었다. 경보 소리로 쓰지 않는다.

## 전투와 위협

| 무엇 | 상태 |
|---|---|
| 전투 기록 `COMBAT_LOG_EVENT_UNFILTERED` | **막힘**. 등록하면 ADDON_ACTION_FORBIDDEN이다. 누가 누구를 쳤는지, 쳐냄과 막기를 알 수 없다 (코드: Attune, DBM) |
| `UnitThreatSituation(파티 토큰)` | 읽힘 (확인: 던전에서 수십만 번 읽어 숨김 0) |
| `UnitDetailedThreatSituation(파티 토큰, "target")` | 읽힘. 대상 위협과 isTanking (확인) |
| ↳ 다섯 값의 뜻 | isTanking, status, scaled(내 어그로 선 대비 %, 100이면 가져감), rawPct(탱커 위협 대비 %), raw(위협 값). 탱커의 rawPct는 낡거나 255에서 막힐 수 있다 (코드: EllesmereUI Forever Essentials). TankAlert 위협 경보의 scaled가 120~231로 읽힌 적이 있어서, 오프탱 경보는 raw끼리 나눈다 |
| 이름표 유닛(nameplateN)의 위협 | 숨김 값. 표시에만 쓸 수 있다 (코드: EllesmereUI) |
| `UNIT_SPELLCAST_SUCCEEDED`의 spellID (나) | 읽힘 (확인) |
| `UNIT_SPELLCAST_SUCCEEDED`의 spellID (다른 파티·공격대원), 멀리 있는 사람의 시전 신호 | **모름**. TankAlert 다른 탱커 도발 실패 경보가 groupCastSpellID.*로 센다 (2026-12-16) |
| `C_Spell.GetSpellCooldown`의 isActive, isOnGCD | 숨김 아님 (코드: EllesmereUI). isOnGCD는 쿨다운 이벤트 밖에서 비어 있을 수 있다. 포에버에서 읽히는지는 **모름**. TankAlert가 쓰다가 2026-12-16에 뺐다(도발 권하기 없앰) |
| `C_Container.GetItemCooldown` (물약, 전투 중) | **모름**. EllesmereUI는 숨김 값 오류를 피하려고 레이드·쐐기 전투에서 읽지 않는다(코드 주석). TankAlert 방어 물약 경보가 potionCooldown.*로 세고, 못 읽으면 마신 때부터 2분으로 본다 (2026-12-16) |
| `UnitClassification`의 레이드 보스 "worldboss", 보스 유닛(boss1~5) | **모름**. TankAlert 방어 물약 경보가 targetClass.*로 센다 (2026-12-16) |
| 도발 저항·면역 | 전투 기록이 막혀서 직접은 모른다. TankAlert는 도발 뒤 0.8초 안에 isTanking이 되는지로 판단한다 (게임에서 **아직 안 봄**) |
| 버프 | 숨김일 수 있다. 정의의 격노는 전투 중에 못 읽는다 (확인) |
| `PLAYER_SWING(duration, swingType)`, `C_SwingTimer`, `PLAYER_SWING_RANGE_UPDATE` | 포에버 전용 평타 신호 (코드: EllesmereUI) |
| `UI_ERROR_MESSAGE`(오류 종류, 글), `GetGameMessageInfo` | 읽힘 (코드: EllesmereUI가 종류 이름을 모두 읽는다). 방향 오류를 읽는지는 **모름**: TankAlert 대상 방향 경보가 세고 있다 |
| 내장 피해 미터 `C_DamageMeter`와 죽음 기록 `C_DeathRecap.GetRecapEvents` | 있다 (코드: EllesmereUI 피해 미터의 포에버 전용 처리). 필드에서 내 죽음 기록을 읽었다 (확인: Death Log, 죽음 3번) |
| ↳ 피해 미터의 죽음 항목 | 내 항목의 `isLocalPlayer`는 숨김이 아니다. 전투 중에는 이름, sourceGUID, deathTimeSeconds가 숨김이다 |
| ↳ 죽음 기록의 칸 | 필드에서는 모두 숨김 없이 읽힌다: sourceName, sourceGUID, destName, destGUID, event, amount, overkill, currentHP, timestamp, critical 등. 몹의 근접 공격(SWING_DAMAGE)에는 spellName, spellId 칸이 없다 (확인: Death Log 저장 파일, 죽음 3번). 인스턴스 PvP에서는 **모름** |
| ↳ 죽음 기록의 `timestamp` | `time()`과 같은 시계다. 초 단위이고 소수점 아래는 밀리초다 (확인: Death Log 저장 파일). EllesmereUI는 가장 새 줄과의 차이를 `-%.1fs`로 보인다 (코드) |
| 적 플레이어의 이름, GUID, 길드, 그 사람이 나를 대상으로 잡았는지 | 바깥 필드에서는 읽힌다. 이름과 나를 노림은 15,630번, GUID는 364번 읽었고 숨김은 0이다. 길드는 비어 있을 때가 많다 (확인: Death Log 읽은 횟수, 2026-12). 인스턴스 PvP에서는 숨김 (코드: EllesmereUI) |
| `UnitPosition` | 인스턴스 안에서는 숨겨진다 (코드: ForeverDungeonRoutes) |
| 몹(NPC) 위치 | 읽을 수 없다. 앞뒤 판단이 안 된다 |

## 파티와 이름

- 이름은 "이름 성" 두 단어다. 채팅 작성자, 길드 목록, 전리품 줄은 띄어 쓴다. (확인)
- `UnitName(unit)`은 성을 두 번째 값으로 돌려준다. `name .. "-" .. realm`처럼 붙이면 "이름-성"이 된다. (확인)
- 출처마다 구분자가 다르므로, 이름을 맞출 때는 구분자를 하나로 통일한다.
- WTF 캐릭터 폴더 이름은 "이름-성"이다.
- `GetRaidRosterInfo(index)`의 셋째 값(파티 번호 1~8)은 EllesmereUI가 포에버에서 쓴다. (코드) Loot Ledger가 본 창의 파티 순서와 번호에 쓰고, 읽힌 횟수를 `LootCountDB.reads`의 `raidGroup.plain/secret/empty`로 센다(2026-12-07).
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

## 창과 메뉴

- `MenuUtil.CreateContextMenu`의 메뉴는 `rootDescription:SetScrollMode(높이)`로 스크롤된다. (코드: BugSack, DBM-GUI, EllesmereUIBags, ForeverCore)
- FontString은 숨김 값도 그대로 보여 준다(`SetText`, `SetFormattedText`). 다만 Lua에서 이어 붙이거나, 견주거나, 저장할 수는 없다. (코드: EllesmereUI 죽음 기록 툴팁이 숨김 기술 이름을 그렇게 보인다)

## 지도와 그 밖

- 미니맵 툴팁 `C_TooltipInfo.GetMinimapMouseover`는 실제 마우스만 따라간다(빌드 70862부터). (코드: Lueur)
