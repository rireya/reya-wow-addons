# 옮겨 온 모의: memo_brackets_sim.py (2026-11-29). 루아를 돌리는 것이 아니라 같은 갈래를 Python으로 흉내 낸다.
# 2026-12-07 "먹은거 (받음) 말고 (O) (X) 로": 득이 하나라도 기록된 판(marks)이면 받은 선입은 (O), 아직이면 (X).
# 메모로만 적은 선입(템 아이디 없음)은 받았는지 알 수 없어서 붙이지 않는다(코드 검토 뒤).
"""Mirror of the new ShareClaims text for each reserve kind. Exits non-zero on FAIL."""
import sys, pathlib, re
sys.stdout.reconfigure(encoding="utf-8")  # 시험 실행기(파이프)로 한글을 보낸다

GOT, NOT_GOT, HEAD = "(O)", "(X)", "[선입] "
LUA = pathlib.Path(__file__).resolve().parents[2] / "addons" / "LootCount" / "LootCount.lua"

def what_of(c, marks):               # mirrors the new Lua
    what = c.get("link") or "?"
    if c.get("link") and c.get("note"):
        what = what + " " + c["note"]
    elif c.get("note"):
        note = c["note"]
        what = note if re.match(r"^\[.*\]$", note, re.S) else "[" + note + "]"
    if marks and c.get("id"):
        what += " " + (GOT if c.get("done") else NOT_GOT)
    return what

link = "|cnIQ3:|Hitem:17740::::::::49:::::::::|h[예언자의 머리장식]|h|r"
cases = [
    ({"owner": "고구마칩", "note": "막넴 지팡이"}, False, "[선입] 고구마칩 [막넴 지팡이]"),
    ({"owner": "고구마칩", "note": "[막넴 지팡이]"}, False, "[선입] 고구마칩 [막넴 지팡이]"),
    ({"owner": "고구마칩", "note": "막넴 지팡이"}, True, "[선입] 고구마칩 [막넴 지팡이]"),
    ({"owner": "Jiho", "link": link, "id": 17740, "note": "법사"}, True, f"[선입] Jiho {link} 법사 (X)"),
    ({"owner": "Arden", "link": link, "id": 17740, "done": True}, True, f"[선입] Arden {link} (O)"),
    ({"owner": "Arden", "link": link}, False, f"[선입] Arden {link}"),
    ({"owner": "누구"}, False, "[선입] 누구 ?"),
]
out, fails = [], []
for claim, marks, want in cases:
    got = HEAD + claim["owner"] + " " + what_of(claim, marks)
    ok = got == want
    out.append(("PASS " if ok else "FAIL ") + got)
    if not ok:
        fails.append(got)

# 소스 확인: 표시는 득이 기록된 판에서만, 글은 (O)/(X)
text = LUA.read_text(encoding="utf-8")
share = text[text.index("local function ShareClaims()"):text.index("local function ClaimRowEnter(")]
for needle in ('local marks = session ~= nil and #(session.items or {}) > 0', 'if marks and claim.id then',
               '(claim.done and L.shareGot or L.shareNotGot)'):
    ok = needle in share
    out.append(("PASS " if ok else "FAIL ") + "Lua: " + needle)
    if not ok:
        fails.append(needle)
for needle in ('shareGot = "(O)"', 'shareNotGot = "(X)"'):
    ok = text.count(needle) == 2          # EN, KO
    out.append(("PASS " if ok else "FAIL ") + "글: " + needle)
    if not ok:
        fails.append(needle)
print("\n".join(out))
sys.exit(1 if fails else 0)
