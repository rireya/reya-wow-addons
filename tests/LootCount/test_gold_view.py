# 옮겨 온 모의: gold_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""본 창 개편 3단계 모의: 거래로 넘긴 템 옮기기(Trades.lua MoveItems), 골팟 화면의 사람별 낸 골드·미납?·
순서(나 → 미납? → 많이 낸 순 → 이름), 아래 한 줄. LootCount.lua view.GoldInfo/GoldSort/GoldFooter와 같은 갈래.
tools/run_tests.py로 돌린다"""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

G = 10000
L = dict(footerGold="받음 %s · 1인당 %s", footerGoldNoShare="받음 %s")


def money(c):
    gold = c // 10000
    return f"{gold:,}골드" if c % 10000 == 0 else f"{gold:,}골드 {(c // 100) % 100}실버"


def move_items(session, entry):
    moved = 0

    def move(items, frm, to):
        nonlocal moved
        for traded in items or []:
            for item in session["items"]:
                if item["id"] == traded["id"] and item["owner"] == frm:
                    item["owner"] = to
                    moved += 1
                    break

    if entry.get("by") and entry.get("who") and entry["by"] != entry["who"]:
        move(entry.get("gaveItems"), entry["by"], entry["who"])
        move(entry.get("gotItems"), entry["who"], entry["by"])
    return moved


def gold_info(session):
    info = {"paid": {}, "trades": {}}
    for t in session.get("trades") or []:
        info["trades"].setdefault(t["who"], []).append(t)
        if not t.get("excluded"):
            info["paid"][t["who"]] = info["paid"].get(t["who"], 0) + t.get("got", 0)
    return info


def unpaid(entry, info, me):
    return entry["key"] != me and len(entry["items"]) > 0 and info["paid"].get(entry["key"], 0) == 0


def gold_sort(entries, info, me):
    def rank(e):
        if e["key"] == me:
            group = 0
        elif unpaid(e, info, me):
            group = 1
        elif info["paid"].get(e["key"], 0) > 0:
            group = 2
        else:
            group = 3
        return (group, -info["paid"].get(e["key"], 0), e["name"])
    return sorted(entries, key=rank)


def gold_text(c):
    """view.GoldText: 1골드 이상이면 골드까지만(실버는 정산 창에), 아니면 Money."""
    return f"{c // 10000:,}골드" if c // 10000 >= 1 else money(c)


def footer(r):
    """view.GoldFooter (2026-11-23 정리 뒤): 인원 수와 안 넘긴 템 수는 넣지 않는다."""
    if r.get("share"):
        return L["footerGold"] % (gold_text(r["got"]), gold_text(r["share"]))
    return L["footerGoldNoShare"] % gold_text(r["got"])


results = []


def check(label, got, want):
    results.append((label, got == want, f"got {got!r}\n      want {want!r}"))


# 1. 공장(루)이 다 가져간 판: 템 4개(A A B C), 만두에게 A 하나 주고 500골드 받음 → 가장 오래된 A만 만두에게
s = {"items": [{"id": 1, "owner": "별"}, {"id": 1, "owner": "별"}, {"id": 2, "owner": "별"}, {"id": 3, "owner": "구름"}]}
n = move_items(s, {"by": "별", "who": "만두", "gaveItems": [{"id": 1}], "got": 500 * G})
check("1 내가 준 템", (n, [i["owner"] for i in s["items"]]), (1, ["만두", "별", "별", "구름"]))
# 2. 같은 템 두 개를 한 번에 주면 두 개 다
n = move_items(s, {"by": "별", "who": "바람", "gaveItems": [{"id": 1}, {"id": 2}]})
check("2 두 칸", (n, [i["owner"] for i in s["items"]]), (2, ["만두", "바람", "바람", "구름"]))
# 3. 상대가 준 템은 내 몫으로(실수로 가져간 템을 돌려받음)
n = move_items(s, {"by": "별", "who": "구름", "gotItems": [{"id": 3}]})
check("3 받은 템", (n, s["items"][3]["owner"]), (1, "별"))
# 4. 준 사람 몫이 아닌 템은 안 옮김(기록에 없는 템, 다른 사람 템)
n = move_items(s, {"by": "별", "who": "만두", "gaveItems": [{"id": 9}, {"id": 3}], "gotItems": [{"id": 2}]})
check("4 못 찾음", (n, [i["owner"] for i in s["items"]]), (1, ["만두", "바람", "바람", "만두"]))

# 5. 골팟 화면: 낸 골드, 미납?, 순서(나 → 미납? → 많이 낸 순 → 나머지 이름순)
session = {"trades": [{"who": "만두", "got": 500 * G}, {"who": "Kaya", "got": 900 * G},
                      {"who": "만두", "got": 700 * G}, {"who": "바람", "got": 0, "gave": 375 * G},
                      {"who": "솔", "got": 300 * G, "excluded": True}]}
info = gold_info(session)
check("5 낸 골드", info["paid"], {"만두": 1200 * G, "Kaya": 900 * G, "바람": 0})   # 뺀 거래만 있으면 칸이 없다(0으로 읽음)
entries = [{"key": k, "name": k, "items": items} for k, items in
           [("만두", [1]), ("Kaya", [1]), ("바람", [1]), ("별", [1, 2, 3]), ("솔", [1]), ("하늘", [])]]
check("5 미납?", [e["key"] for e in entries if unpaid(e, info, "별")], ["바람", "솔"])
check("5 순서", [e["key"] for e in gold_sort(entries, info, "별")], ["별", "바람", "솔", "만두", "Kaya", "하늘"])

# 6. 아래 한 줄
check("6 1인당", footer({"got": 13300 * G, "share": 332 * G}), "받음 13,300골드 · 1인당 332골드")
check("6 실버는 버림", footer({"got": 13300 * G + 5000, "share": 332 * G + 5000}), "받음 13,300골드 · 1인당 332골드")
check("6 1인당 없음", footer({"got": 0}), "받음 0골드")

out = []
for label, passed, detail in results:
    out.append(("PASS " if passed else "FAIL ") + label + ("" if passed else "\n      " + detail))
failed = [r for r in results if not r[1]]
out.append(f"ALL PASS ({len(results)} checks)" if not failed else f"{len(failed)} FAILED of {len(results)}")
print("\n".join(out))
print(out[-1])
sys.exit(1 if failed else 0)
