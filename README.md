# reya-wow-addons

WoW Forever(한국어 클라이언트)에서 쓰려고 만든 애드온 모음입니다.
*Addons made for WoW Forever (koKR client). English text in game is the default; Korean shows on a Korean client.*

| 애드온 | 하는 일 | 명령어 |
|---|---|---|
| **Loot Ledger** (폴더 `LootCount`) | 던전과 공격대에서 파티원마다 가져간 귀속 템을 셉니다. 선입, 주사위 규칙, 전리품 주사위 기록, 전리품 나누기, 골팟 거래 기록과 정산까지 합니다. | `/득`, `/lootledger` |
| **TankAlert** | 탱커용 경보입니다: 파티원 어그로, 위협, 도발 결과, 태세나 버프 없음, 자동 공격 꺼짐, 대상 방향 틀림. 풀 전에 파티 마나도 보여 줍니다. | `/tankalert` |
| **ChatLevel** | 레벨을 아는 사람의 채팅 앞에 레벨을 붙입니다. | `/chatlevel` |
| **RetailSync** | 리테일에서 맞춘 설정을 포에버에 한 번 적용하고, 되돌릴 수 있습니다. | `/retailsync` |
| **Death Log** (폴더 `DeathLog`) | 죽었을 때 근처에 있던 적 플레이어와 마지막에 맞은 공격을 기록합니다. 플레이어와 얽힌 죽음이면 창으로 보여 줘서, 누가 죽였는지 알 수 있습니다. | `/죽음`, `/deathlog` |

## 설치

깃허브 Releases에서 `<애드온>-<버전>.zip`을 받아 `World of Warcraft\_forever_\Interface\AddOns\`에 풉니다.
*Download a release zip and extract it into `_forever_\Interface\AddOns\`.*

## 개발

- 저장소의 `addons/<폴더>`가 원본입니다. 게임의 AddOns 폴더는 그 폴더를 가리키는 연결(정션)입니다.
- 새 컴퓨터에서는 저장소를 받은 뒤 한 번 실행합니다(Python 3.12 이상):

  ```
  python -I tools/setup.py --forever "R:/Blizzard/World of Warcraft/_forever_"
  ```

- 규칙과 도구는 [CLAUDE.md](CLAUDE.md)에 있습니다. 포에버에서 애드온이 읽을 수 있는 것은 [docs/forever-api.md](docs/forever-api.md)에 있습니다.
- 검사는 `python -I tools/check.py`, 시험은 `python -I tools/run_tests.py`, zip은 `python -I tools/package.py --all`입니다.

## 함께 넣은 라이브러리

Loot Ledger의 미니맵 단추에 쓰는 라이브러리 4개는 원래 만든 분들의 것입니다. 애드온에 넣어 쓰도록 만든 라이브러리라서 함께 넣었습니다.

- LibStub: Kaelten, Cladhaire, ckknight, Mikk, Ammo, Nevcairiel, joshborke (public domain)
- CallbackHandler-1.0: Nevcairiel 등 Ace3 팀
- LibDataBroker-1.1: tekkub
- LibDBIcon-1.0: funkehdude(Funkeh), nebula169
