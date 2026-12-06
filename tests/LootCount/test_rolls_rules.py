# 옮겨 온 모의: rolls_rules_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""Mirror of Rolls.lua Rank (with the new 낮은 수), Announce (result + top three + tied-out line) and the
scroll bar maths, on made-up rounds. Exits non-zero on FAIL."""
import sys, pathlib, math
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

TOP_LINES, MAX_ROWS, ROW = 3, 5, 20
MODE_NAME = {"need": "저득 우선", "nogain": "무득자만", "high": "높은 수", "low": "낮은 수"}

def count_label(c):
    return "무득" if c == 0 else f"{c}득"

def rank(rolls, mode, tie_out=True, only=None):
    """only: [새 판]이 받는 사람(재주사위는 동수자만, 2026-12-06). None이면 누구나."""
    lst = []
    for r in rolls:
        r = dict(r)
        r["badRange"] = r.get("range", (1, 100)) != (1, 100)
        r["hasLoot"] = mode == "nogain" and r.get("count", 0) > 0
        r["notTied"] = only is not None and r["key"] not in only
        r["eligible"] = r.get("member", True) and not r["badRange"] and not r["hasLoot"] and not r["notTied"]
        r["tiedOut"] = False
        lst.append(r)
    def key(r):
        k = [0 if r["eligible"] else 1]
        k.append(r["count"] if (mode == "need" and r["eligible"]) else 0)
        k.append(r["roll"] if mode == "low" else -r["roll"])
        k.append(r["at"])
        return tuple(k)
    lst.sort(key=key)
    out, i = [], 0
    while i < len(lst) and lst[i]["eligible"]:
        first, group, j = lst[i], [lst[i]], i + 1
        while j < len(lst) and lst[j]["eligible"] and lst[j]["roll"] == first["roll"] and (mode != "need" or lst[j]["count"] == first["count"]):
            group.append(lst[j]); j += 1
        if len(group) == 1:
            return lst, first, None, out
        if not tie_out:
            return lst, None, group, out
        for r in group:
            r["tiedOut"] = True
            out.append(r)
        i = j
    return lst, None, None, out

def announce(rolls, mode, tie_out=True, item="[템]"):
    lst, winner, tied, out = rank(rolls, mode, tie_out)
    head = (item + " · " if item else "") + MODE_NAME[mode]
    if winner:
        lines = [head]
    elif tied or out:
        names = ", ".join(r["key"] for r in (tied or out))
        lines = [f"{head} · {'동점' if tied else '모두 동수 탈락'}: {names} · 다시 굴려 주세요"]
    else:
        return []
    n = 0
    for r in lst:
        if n >= TOP_LINES or not r["eligible"]:
            break
        if not r["tiedOut"]:
            n += 1
            text = f"{n}. {r['key']} {r['roll']}"
            if mode == "need":
                text += f" ({count_label(r.get('count', 0))})"
            lines.append(text)
    if winner and out:
        lines.append("동수 탈락: " + ", ".join(f"{r['key']} {r['roll']}" for r in out))
    return lines

def thumb(total, scroll):
    visible = min(total, MAX_ROWS)
    scroll = max(0, min(scroll, total - visible))
    if total <= MAX_ROWS:
        return scroll, None
    height = MAX_ROWS * ROW
    th = max(12, math.floor(height * MAX_ROWS / total))
    free, rng = height - th, total - MAX_ROWS
    return scroll, (th, -free * scroll / rng)

out, fails = [], []
def check(label, got, want):
    ok = got == want
    out.append(("PASS " if ok else "FAIL ") + label)
    if not ok:
        out.append(f"     got  {got}\n     want {want}")
        fails.append(label)

def R(key, roll, count=0, at=0, **kw):
    return {"key": key, "roll": roll, "count": count, "at": at, **kw}

raid = [R("만두", 87, 0, 1), R("바람", 12, 0, 2), R("구름", 95, 2, 3), R("하늘", 50, 1, 4, range=(1, 50)),
        R("별", 77, 0, 5), R("달", 3, 1, 6), R("해", 64, 1, 7), R("비", 41, 0, 8)]

lines = announce(raid, "need")
out.append("--- 저득 우선, 8명"); out += ["  " + l for l in lines]
check("need: winner = fewest items then highest; top 3 with counts",
      lines, ["[템] · 저득 우선", "1. 만두 87 (무득)", "2. 별 77 (무득)", "3. 비 41 (무득)"])

lines = announce(raid, "low")
out.append("--- 낮은 수, 8명"); out += ["  " + l for l in lines]
check("low: smallest roll wins; top 3 lowest first, no counts",
      lines, ["[템] · 낮은 수", "1. 달 3", "2. 바람 12", "3. 비 41"])

lines = announce(raid, "high")
check("high: biggest roll wins", lines[:2], ["[템] · 높은 수", "1. 구름 95"])

lines = announce(raid, "nogain")
check("nogain: players with loot are not ranked", lines[1:], ["1. 만두 87", "2. 별 77", "3. 비 41"])

tie = [R("만두", 87, 0, 1), R("바람", 87, 0, 2), R("구름", 60, 0, 3), R("별", 40, 0, 4), R("비", 20, 0, 5)]
lines = announce(tie, "high")
out.append("--- 높은 수, 1위 동점(동수 탈락)"); out += ["  " + l for l in lines]
check("tie-out: tied pair drops, next wins, tied-out listed once",
      lines, ["[템] · 높은 수", "1. 구름 60", "2. 별 40", "3. 비 20", "동수 탈락: 만두 87, 바람 87"])

lines = announce(tie, "high", tie_out=False)
check("tie without tie-out: asks to roll again, still shows top 3",
      lines, ["[템] · 높은 수 · 동점: 만두, 바람 · 다시 굴려 주세요", "1. 만두 87", "2. 바람 87", "3. 구름 60"])

lines = announce([R("만두", 50, 0, 1), R("바람", 50, 0, 2)], "high")
check("all tied out: names only in the result line", lines, ["[템] · 높은 수 · 모두 동수 탈락: 만두, 바람 · 다시 굴려 주세요"])

check("one roll: the first line plus 1st place", announce([R("만두", 42)], "high"), ["[템] · 높은 수", "1. 만두 42"])
check("no item linked: the rule alone", announce([R("만두", 42), R("바람", 7)], "low", item=None)[0], "낮은 수")
forty = [R(f"p{i}", (i * 37) % 100 + 1, i % 3, i) for i in range(1, 41)]
lines = announce(forty, "need")
check(f"40 players: announce stays at {len(lines)} lines", len(lines) <= 1 + TOP_LINES + 1, True)

# 재주사위는 동수자만(2026-12-06): [새 판]이 동점자만 받으면 다른 사람 굴림은 "동수자 아님"으로 빠진다.
only = {"만두", "바람"}
lst, winner, tied, out_ = rank([R("만두", 40, 0, 1), R("바람", 70, 0, 2), R("구름", 95, 0, 3)], "high", only=only)
check("rematch: only the tied players count", (winner["key"], [r["key"] for r in lst if r["notTied"]]), ("바람", ["구름"]))
lst, winner, tied, out_ = rank([R("구름", 95, 0, 1)], "high", only=only)
check("rematch: nobody from the tie rolled yet", winner, None)
lst, winner, tied, out_ = rank([R("구름", 95, 0, 1)], "high")
check("no rematch limit: anyone", winner["key"], "구름")

check("scroll: 4 rows -> no bar", thumb(4, 3), (0, None))
check("scroll: 9 rows, top", thumb(9, 0), (0, (55, 0.0)))
check("scroll: 9 rows, scrolled past the end clamps to the last page", thumb(9, 99), (4, (55, -45.0)))
check("scroll: 40 rows, thumb never shorter than 12", thumb(40, 35)[1][0], 12)

print("\n".join(out))
sys.exit(1 if fails else 0)
