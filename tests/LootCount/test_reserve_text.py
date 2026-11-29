# 옮겨 온 모의: memo_brackets_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
"""Mirror of the new ShareClaims text for each reserve kind. Exits non-zero on FAIL."""
import sys, pathlib, re
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

GOT, HEAD = "(받음)", "[선입] "

def what_of(c):                      # mirrors the new Lua
    what = c.get("link") or "?"
    if c.get("link") and c.get("note"):
        what = what + " " + c["note"]
    elif c.get("note"):
        note = c["note"]
        what = note if re.match(r"^\[.*\]$", note, re.S) else "[" + note + "]"
    if c.get("done"):
        what += " " + GOT
    return what

link = "|cnIQ3:|Hitem:17740::::::::49:::::::::|h[예언자의 머리장식]|h|r"
cases = [
    ({"owner": "고구마칩", "note": "막넴 지팡이"}, "[선입] 고구마칩 [막넴 지팡이]"),
    ({"owner": "고구마칩", "note": "[막넴 지팡이]"}, "[선입] 고구마칩 [막넴 지팡이]"),
    ({"owner": "고구마칩", "note": "막넴 지팡이", "done": True}, "[선입] 고구마칩 [막넴 지팡이] (받음)"),
    ({"owner": "Jiho", "link": link, "note": "법사"}, f"[선입] Jiho {link} 법사"),
    ({"owner": "Arden", "link": link}, f"[선입] Arden {link}"),
    ({"owner": "누구"}, "[선입] 누구 ?"),
]
out, fails = [], []
for claim, want in cases:
    got = HEAD + claim["owner"] + " " + what_of(claim)
    ok = got == want
    out.append(("PASS " if ok else "FAIL ") + got)
    if not ok:
        fails.append(got)
print("\n".join(out))
sys.exit(1 if fails else 0)
