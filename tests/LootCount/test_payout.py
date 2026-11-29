# 옮겨 온 모의: payout_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""Payout.lua 정산 셈 모의: Settlement(거래 합계 + 공대장 지출 → 1인당·파티당·나머지)와 AnnounceLines.
Payout.lua와 같은 이름·같은 갈래로 짠다. tools/run_tests.py로 돌린다"""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

L = dict(TR_GOLD="%s골드", TR_SILVER="%d실버", TR_COPPER="%d코퍼",
         PO_LINE_GOT="받음 %s", PO_LINE_SPEND="공대장 지출 %s", PO_LINE_SHARE="1인당 %s (%d명)",
         PO_LINE_SHARE_PLUS="1인당 %s (%d명, N+1)", PO_PARTY="파티당 %s (%d파티)", PO_PARTY_REST="%d명 파티 %s",
         PO_LEFT="나머지 %s")
G = 10000


def commas(number):
    text = str(number)[::-1]
    return ",".join(text[i:i + 3] for i in range(0, len(text), 3))[::-1]


def money(copper):
    copper = int(copper or 0)
    gold, silver, rest = copper // 10000, (copper // 100) % 100, copper % 100
    parts = []
    if gold > 0:
        parts.append(L["TR_GOLD"] % commas(gold))
    if silver > 0:
        parts.append(L["TR_SILVER"] % silver)
    if rest > 0:
        parts.append(L["TR_COPPER"] % rest)
    return " ".join(parts) if parts else L["TR_GOLD"] % "0"


def settlement(session, auto_people):
    payout = session.get("payout") or {}
    got = gave = 0
    for trade in session.get("trades") or []:
        if not trade.get("excluded"):
            got += trade.get("got", 0)
            gave += trade.get("gave", 0)
    spend = payout.get("spend") or 0
    pot = got + spend
    people = payout.get("headcount") or auto_people
    plus = bool(payout.get("plusOne"))
    divisor = people + (1 if plus else 0)
    r = dict(got=got, gave=gave, spend=spend, pot=pot, people=people, plusOne=plus, divisor=divisor)
    if people > 0 and pot > 0:
        share = (pot // divisor // 10000) * 10000      # 골드 단위로 내림(T-Raid처럼)
        if share == 0:
            share = (pot // divisor // 100) * 100       # 1골드도 안 되면 실버 단위
        r.update(share=share, parties=people // 5, restSeats=people % 5, left=pot - share * people)
    return r


def announce_lines(r):
    first = L["PO_LINE_GOT"] % money(r["got"])
    if r["spend"] > 0:
        first += " · " + L["PO_LINE_SPEND"] % money(r["spend"])
    lines = [first, (L["PO_LINE_SHARE_PLUS"] if r["plusOne"] else L["PO_LINE_SHARE"]) % (money(r["share"]), r["people"])]
    parts = []
    if r["parties"] > 0:
        parts.append(L["PO_PARTY"] % (money(r["share"] * 5), r["parties"]))
    if r["restSeats"] > 0:
        parts.append(L["PO_PARTY_REST"] % (r["restSeats"], money(r["share"] * r["restSeats"])))
    if r["left"] > 0:
        parts.append(L["PO_LEFT"] % money(r["left"]))
    if parts:
        lines.append(" · ".join(parts))
    return lines


results = []


def check(label, got, expected):
    results.append((label, got == expected, f"got {got!r}\n      want {expected!r}"))


def trades(*pairs):
    return [{"got": g, "gave": v} for g, v in pairs]


# 1. 계획에 보인 예: 받음 12,400 + 공대장 지출 500, 20명
s = {"trades": trades((12000 * G, 0), (400 * G, 0), (0, 3000 * G)), "payout": {"spend": 500 * G, "headcount": 20}}
r = settlement(s, 99)
check("1 기본", announce_lines(r), ["받음 12,400골드 · 공대장 지출 500골드", "1인당 645골드 (20명)", "파티당 3,225골드 (4파티)"])
check("1 지급은 셈에 안 들어감", (r["gave"], r["pot"]), (3000 * G, 12900 * G))

# 2. N+1: 12,900 ÷ 21 = 614.28 → 614, 나머지 = 12,900 - 614×20 = 620(한 몫 + 끝전)
s["payout"]["plusOne"] = True
check("2 N+1", announce_lines(settlement(s, 99)),
      ["받음 12,400골드 · 공대장 지출 500골드", "1인당 614골드 (20명, N+1)", "파티당 3,070골드 (4파티) · 나머지 620골드"])

# 3. 23명: 4파티 + 3명 파티
s = {"trades": trades((23000 * G, 0)), "payout": {"headcount": 23}}
check("3 23명", announce_lines(settlement(s, 0)),
      ["받음 23,000골드", "1인당 1,000골드 (23명)", "파티당 5,000골드 (4파티) · 3명 파티 3,000골드"])

# 4. 3명(파티 하나도 안 참)
s = {"trades": trades((90 * G, 0)), "payout": {"headcount": 3}}
check("4 3명", announce_lines(settlement(s, 0)), ["받음 90골드", "1인당 30골드 (3명)", "3명 파티 90골드"])

# 5. 1골드도 안 되는 몫: 7골드를 10명 → 70실버
s = {"trades": trades((7 * G, 0)), "payout": {"headcount": 10}}
check("5 실버 몫", announce_lines(settlement(s, 0)), ["받음 7골드", "1인당 70실버 (10명)", "파티당 3골드 50실버 (2파티)"])

# 6. 인원 비움 → 그룹 인원(자동) 5명
s = {"trades": trades((1000 * G, 0))}
r = settlement(s, 5)
check("6 자동 인원", (r["people"], r["share"]), (5, 200 * G))

# 7. 인원 0, 금액 0 → 셈 없음
check("7 인원 0", "share" in settlement({"trades": trades((10 * G, 0)), "payout": {"headcount": 0}}, 0), False)
check("7 금액 0", "share" in settlement({"trades": [], "payout": {"headcount": 5}}, 5), False)

# 8. 정산에서 뺀 거래는 합계에 안 들어감
s = {"trades": [{"got": 500 * G, "gave": 0}, {"got": 100 * G, "gave": 0, "excluded": True}], "payout": {"headcount": 5}}
check("8 뺀 거래", settlement(s, 0)["got"], 500 * G)

# 9. 실버·코퍼가 섞인 합계: 몫은 골드로 내리고 끝전은 나머지
s = {"trades": trades((1234 * G + 5678, 0)), "payout": {"headcount": 4}}
check("9 끝전", announce_lines(settlement(s, 0)),
      ["받음 1,234골드 56실버 78코퍼", "1인당 308골드 (4명)", "4명 파티 1,232골드 · 나머지 2골드 56실버 78코퍼"])

# 10. 리테일 실제 판(2026-11-07): 받음 180,000 + 공대장 지출 30,000, 20명 → 파티당 52,500(실제 지급액과 같음)
s = {"trades": trades((180000 * G, 0), (0, 199500 * G)), "payout": {"spend": 30000 * G, "headcount": 20}}
check("10 리테일 실제 판", announce_lines(settlement(s, 0)),
      ["받음 180,000골드 · 공대장 지출 30,000골드", "1인당 10,500골드 (20명)", "파티당 52,500골드 (4파티)"])

out = []
for label, passed, detail in results:
    out.append(("PASS " if passed else "FAIL ") + label + ("" if passed else "\n      " + detail))
failed = [r for r in results if not r[1]]
out.append(f"ALL PASS ({len(results)} checks)" if not failed else f"{len(failed)} FAILED of {len(results)}")
print("\n".join(out))
print(out[-1])
sys.exit(1 if failed else 0)
