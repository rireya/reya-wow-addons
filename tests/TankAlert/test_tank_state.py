# 옮겨 온 모의: fury_dungeon_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""When does TankAlert check the tank stance/buff? Mirrors of the three WantsTankState versions:
before 11/22 (original), 11/22 (paladin everywhere) and now. Exits non-zero on any FAIL."""
import sys, pathlib
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다
def original(cls, inst, role, dead, taxi):
    return inst == "party" and role == "TANK"
def nov22(cls, inst, role, dead, taxi):
    if dead or taxi:
        return False
    if cls == "PALADIN":
        return role not in ("HEALER", "DAMAGER")
    return inst == "party" and role == "TANK"
def now(cls, inst, role, dead, taxi):
    if dead:
        return False
    return inst == "party" and role == "TANK"

cases = []
for cls in ("PALADIN", "WARRIOR", "DRUID"):
    for inst, role in (("none", "NONE"), ("none", "TANK"), ("party", "TANK"), ("party", "NONE"),
                       ("party", "DAMAGER"), ("party", "HEALER"), ("raid", "TANK"), ("pvp", "NONE")):
        cases.append((cls, inst, role, False, False))
    cases.append((cls, "none", "NONE", False, True))      # on a flight path
    cases.append((cls, "party", "TANK", True, False))     # dead in a dungeon
out, fails = [], 0
for c in cases:
    o, d, n = original(*c), nov22(*c), now(*c)
    dead = c[3]
    ok = (n == o) if not dead else (n is False)
    fails += not ok
    out.append(f"{'PASS' if ok else 'FAIL'} {c[0]:7} inst={c[1]:5} role={c[2]:7} dead={c[3]!s:5} taxi={c[4]!s:5} "
               f"| before={o!s:5} 11/22={d!s:5} now={n!s:5}")
pal_world = [c for c in cases if c[0] == "PALADIN" and c[1] != "party" and now(*c)]
out.append(f"{'PASS' if not pal_world else 'FAIL'} paladin is never checked outside a 5-man dungeon now: {pal_world}")
fails += bool(pal_world)
print("\n".join(out))
sys.exit(1 if fails else 0)
