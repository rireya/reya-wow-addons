# 옮겨 온 모의: board_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""골팟 템 목록 모의: MoveItems가 판 기록(item.sale)을 적고, 목록은 안 넘긴 템(공장 몫) → 판 템(최근 거래부터,
같은 거래는 떨어진 순) → 그 밖의 템. 값 칸: 그 거래의 골드(+같이 판 수), "같은 거래", "따로 냄", "미납?", "경매 전".
LootCount.lua view.BoardLines/BoardPrice와 Trades.lua MoveItems의 갈래. tools/run_tests.py로 돌린다"""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

G = 10000
L = dict(boardUnsold="아직 안 넘긴 템 %d", boardSold="판 템 %d (최근 것부터)", boardOther="그 밖의 템 %d",
         boardBefore="경매 전", boardSameTrade="같은 거래", boardPaidElsewhere="따로 냄", goldUnpaid="미납?",
         boardBundle="%s (%d개)")


def paid_money(c):
    return f"{c // 10000:,}"


def move_items(session, entry, seq):
    moved, sale = 0, None

    def move(items, frm, to, selling):
        nonlocal moved, sale
        for traded in items or []:
            for item in session["items"]:
                if item["id"] == traded and item["owner"] == frm:
                    item["owner"] = to
                    moved += 1
                    if selling:
                        item["sale"] = {"at": entry["at"], "who": to, "gold": entry.get("got", 0), "seq": seq,
                                        "first": True if sale is None else None}
                        if sale is None:
                            sale = item["sale"]
                        sale["count"] = sale.get("count", 0) + 1
                    else:
                        item.pop("sale", None)
                    break

    move(entry.get("gaveItems"), entry["by"], entry["who"], True)
    move(entry.get("gotItems"), entry["who"], entry["by"], False)
    return moved


def board_lines(session, me):
    unsold, sold, other = [], [], []
    for index, item in enumerate(session["items"]):
        if item["owner"] == me:
            unsold.append(item)
        elif item.get("sale"):
            sold.append((index, item))
        else:
            other.append(item)
    sold.sort(key=lambda p: (-p[1]["sale"]["at"], -p[1]["sale"]["seq"], p[0]))
    lines = []
    if unsold:
        lines.append(("head", L["boardUnsold"] % len(unsold)))
        lines += [("unsold", i["name"]) for i in unsold]
    if sold:
        lines.append(("head", L["boardSold"] % len(sold)))
        lines += [("sold", i["name"]) for _, i in sold]
    if other:
        lines.append(("head", L["boardOther"] % len(other)))
        lines += [("other", i["name"]) for i in other]
    return lines, len(unsold)


def board_price(item, paid, me):
    if item["owner"] == me:
        return L["boardBefore"]
    sale = item.get("sale")
    if not sale:
        return "-"
    if not sale.get("first"):
        return L["boardSameTrade"]
    if sale["gold"] > 0:
        text = paid_money(sale["gold"])
        return L["boardBundle"] % (text, sale["count"]) if sale.get("count", 1) > 1 else text
    return L["boardPaidElsewhere"] if paid.get(sale["who"], 0) > 0 else L["goldUnpaid"]


results = []


def check(label, got, want):
    results.append((label, got == want, f"got {got!r}\n      want {want!r}"))


me = "별"
items = [{"id": n, "name": f"템{n}", "owner": me} for n in range(1, 7)] + [{"id": 9, "name": "템9", "owner": "구름"}]
session = {"items": items}
trades = [  # (at, who, got, gaveItems, gotItems)
    (100, "만두", 500 * G, [1], []),          # 판매
    (110, "Jiho", 1200 * G, [], []),       # 골드만 먼저
    (120, "바람", 1000 * G, [2, 3], []),      # 두 개 묶어서
    (130, "Jiho", 0, [4], []),             # 템만(골드는 따로 냄)
    (140, "구름", 0, [5], []),                # 템만, 골드 없음 → 미납?
    (150, "만두", 0, [], [1]),                # 만두가 템1을 돌려줌 → 다시 안 판 템
]
paid = {}
moves = []
for seq, (at, who, got, gave, back) in enumerate(trades, 1):
    paid[who] = paid.get(who, 0) + got
    moves.append(move_items(session, {"at": at, "by": me, "who": who, "got": got, "gaveItems": gave, "gotItems": back}, seq))
check("1 옮긴 수", moves, [1, 0, 2, 1, 1, 1])
check("1 판 기록", (items[1]["sale"]["first"], items[1]["sale"]["count"], items[2]["sale"].get("first")), (True, 2, None))
check("1 돌려받은 템", (items[0]["owner"], "sale" in items[0]), (me, False))
lines, unsold = board_lines(session, me)
check("2 목록", lines, [("head", "아직 안 넘긴 템 2"), ("unsold", "템1"), ("unsold", "템6"),
                       ("head", "판 템 4 (최근 것부터)"), ("sold", "템5"), ("sold", "템4"), ("sold", "템2"), ("sold", "템3"),
                       ("head", "그 밖의 템 1"), ("other", "템9")])
check("2 안 넘긴 수", unsold, 2)
prices = {i["name"]: board_price(i, paid, me) for i in items}
check("3 값 칸", prices, {"템1": "경매 전", "템2": "1,000 (2개)", "템3": "같은 거래", "템4": "따로 냄", "템5": "미납?",
                         "템6": "경매 전", "템9": "-"})

out = []
for label, passed, detail in results:
    out.append(("PASS " if passed else "FAIL ") + label + ("" if passed else "\n      " + detail))
failed = [r for r in results if not r[1]]
out.append(f"ALL PASS ({len(results)} checks)" if not failed else f"{len(failed)} FAILED of {len(results)}")
print("\n".join(out))
print(out[-1])
sys.exit(1 if failed else 0)
