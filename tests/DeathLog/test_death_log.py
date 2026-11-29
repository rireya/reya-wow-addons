"""Death Log 모의: addons/DeathLog/DeathLog.lua의 같은 이름 함수를 같은 갈래로 흉내 낸다.
적 고르기와 순서(SnapshotEnemies), 이름표 글(EnemyName, EnemyLabel, NearLine), 마지막 공격(KillingHit, HitText,
FirstLine), 알릴지(ShouldAnnounce), 죽음 기록 고르기(PickRecapID), 쓸 만한지(Usable), 지난번 기록인지(IsFresh).
흉내 내지 않는 것: 직업 색 칠하기(ClassColored), 기술 번호로 이름 찾기(C_Spell.GetSpellName). 이름은 모두 지어낸 것이다.
2026-11-29 코드 검토 뒤 고침: 빈 기술 이름, 치유 줄 건너뛰기, 레벨 ??, 같은 번호면 다음 세션, 시계 세 가지."""
import math
import pathlib
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

WINDOW_SECONDS, MAX_ENEMIES, CHAT_NAMES = 60, 10, 3
FRESH_SECONDS, RECENT_SECONDS, EPOCH_SECONDS = 30, 3600, 1000000000
SECRET = object()
L = {  # DeathLog.lua의 KO 글과 같아야 한다
    "PREFIX": "|cffcc3333[Death Log]|r ",
    "LAST_HIT": "마지막 공격: %s",
    "LAST_HIT_UNKNOWN": "마지막 공격: 알 수 없음",
    "MELEE": "근접 공격",
    "UNKNOWN_SPELL": "알 수 없는 공격",
    "OVERKILL": "넘침 %s",
    "NEAR": "근처 적: %s",
    "NO_ENEMY": "근처에서 본 적 플레이어 없음",
    "MORE": "외 %d명",
    "ON_ME": "나를 노림",
}


def word(value):
    """Word: 숨김 값이 아닌 빈 글이 아닌 글만"""
    return value if isinstance(value, str) and value != "" else None


def commas(number):
    sign = "-" if number < 0 else ""
    return sign + f"{int(math.floor(abs(number) + 0.5)):,}"


def full_name(e):
    return e["name"] + (" " + e["surname"] if e.get("surname") else "")


# --- DeathLog.lua와 같은 갈래 ---
def snapshot_enemies(enemies, now):
    out = []
    for e in enemies.values():
        if now - e["last"] > WINDOW_SECONDS:
            continue
        on_me = e.get("targeting")
        out.append({
            "name": e["name"], "surname": e.get("surname"), "class": e.get("class"), "level": e.get("level"),
            "guild": e.get("guild"), "ago": math.floor(now - e["last"]),
            "onMeAgo": math.floor(now - on_me) if on_me is not None and now - on_me <= WINDOW_SECONDS else None,
            "targeted": e.get("targeted"), "full": full_name(e),
        })
    out.sort(key=lambda e: (e["onMeAgo"] is None, e["onMeAgo"] or 0, e["ago"], e["full"]))
    return out[:MAX_ENEMIES]


def level_text(level):
    return "??" if not isinstance(level, (int, float)) or level <= 0 else str(level)


def enemy_name(e):
    parts = ([e["class"]] if e.get("class") else []) + [level_text(e.get("level"))]
    if e.get("guild"):
        parts.append("<" + e["guild"] + ">")
    return full_name(e) + "(" + " ".join(parts) + ")"


def enemy_label(e):
    return enemy_name(e) + (" " + L["ON_ME"] if e.get("onMeAgo") is not None else "")


def near_line(enemies):
    if not enemies:
        return L["NO_ENEMY"]
    text = " · ".join(enemy_label(e) for e in enemies[:CHAT_NAMES])
    if len(enemies) > CHAT_NAMES:
        text += " " + L["MORE"] % (len(enemies) - CHAT_NAMES)
    return L["NEAR"] % text


def is_heal(hit):
    return hit.get("isHeal") is True or (isinstance(hit.get("event"), str) and "_HEAL" in hit["event"])


def killing_hit(death):
    return next((hit for hit in death.get("hits") or [] if not is_heal(hit)), None)


def hit_text(hit, with_overkill=False):
    name = word(hit.get("spellName"))
    if not name and isinstance(hit.get("event"), str) and "SWING" in hit["event"]:
        name = L["MELEE"]
    text = name or L["UNKNOWN_SPELL"]
    if isinstance(hit.get("amount"), (int, float)):
        text += " " + commas(hit["amount"])
    if with_overkill and isinstance(hit.get("overkill"), (int, float)) and hit["overkill"] > 0:
        text += " (" + L["OVERKILL"] % commas(hit["overkill"]) + ")"
    return text


def place(death):
    zone = death.get("zone") or ""
    return zone + (" · " + death["subzone"] if death.get("subzone") and death["subzone"] != zone else "")


def first_line(death):
    hit = killing_hit(death)
    last = L["LAST_HIT_UNKNOWN"]
    if hit:
        killer = word(hit.get("sourceName"))
        last = L["LAST_HIT"] % (hit_text(hit) + (" (" + killer + ")" if killer else ""))
    return L["PREFIX"] + place(death) + " · " + last


def should_announce(death):
    if death.get("enemies"):
        return True
    hit = killing_hit(death)
    guid = word(hit.get("sourceGUID")) if hit else None
    return guid is not None and guid.startswith("Player")


def pick_recap_id(sessions, last):
    """sessions: [Current의 combatSources, Overall의 combatSources]. 지난번(last)과 같으면 다음 세션을 본다."""
    saw_same = False
    for sources in sessions:
        best = None
        for src in sources or []:
            rid = src.get("deathRecapID")
            if src.get("isLocalPlayer") and rid is not SECRET and isinstance(rid, (int, float)) and rid > 0:
                best = rid if best is None or rid > best else best
        if best is not None:
            if best != last:
                return best
            saw_same = True
    return None


def usable(hits):
    hit = hits[0] if hits else None
    return hit is not None and (isinstance(hit.get("amount"), (int, float)) or word(hit.get("spellName")) is not None
                                or isinstance(hit.get("spellId"), (int, float))
                                or isinstance(hit.get("timestamp"), (int, float)))


def is_fresh(hits, clock, stamp, server):
    newest = hits[0].get("timestamp") if hits else None
    if not isinstance(newest, (int, float)):
        return True
    if newest >= EPOCH_SECONDS:
        return abs(newest - stamp) <= FRESH_SECONDS or abs(newest - server) <= FRESH_SECONDS
    if clock - RECENT_SECONDS <= newest <= clock + FRESH_SECONDS:
        return clock - newest <= FRESH_SECONDS
    return True


# --- 시험 ---
def enemy(name, last, **extra):
    return {"name": name, "last": last, **extra}


def test_window_keeps_60_seconds():
    picked = snapshot_enemies({"a": enemy("Arden", 40), "b": enemy("Bram", 39.5)}, 100)
    assert [e["name"] for e in picked] == ["Arden"], picked


def test_targeting_me_comes_first_newest_first():
    enemies = {"a": enemy("Arden", 98), "b": enemy("Bram", 90, targeting=95), "c": enemy("Cato", 80, targeting=99),
               "d": enemy("Dara", 99)}
    assert [e["name"] for e in snapshot_enemies(enemies, 100)] == ["Cato", "Bram", "Dara", "Arden"]


def test_stale_targeting_is_not_on_me():
    picked = snapshot_enemies({"a": enemy("Arden", 95, targeting=30)}, 100)
    assert picked[0]["onMeAgo"] is None, picked


def test_at_most_ten():
    many = {str(i): enemy(f"P{i:02d}", 100 - i) for i in range(15)}
    picked = snapshot_enemies(many, 100)
    assert len(picked) == 10 and picked[0]["name"] == "P00", picked


def test_labels():
    assert enemy_label({"name": "Arden", "surname": "Vale", "class": "도적", "level": 60, "guild": "새벽빛",
                        "onMeAgo": 2}) == "Arden Vale(도적 60 <새벽빛>) 나를 노림"
    assert enemy_label({"name": "Jiho", "class": "전사", "level": -1, "onMeAgo": None}) == "Jiho(전사 ??)"
    assert enemy_label({"name": "Jiho"}) == "Jiho(??)", "레벨을 못 읽어도 ??"


def test_near_line_caps_names():
    enemies = [{"name": n, "level": 60, "onMeAgo": None} for n in ("Arden", "Bram", "Cato", "Dara", "Eli")]
    assert near_line(enemies) == "근처 적: Arden(60) · Bram(60) · Cato(60) 외 2명", near_line(enemies)
    assert near_line([]) == "근처에서 본 적 플레이어 없음"


def test_hit_texts():
    assert hit_text({"spellName": "사악한 일격", "amount": 1234}) == "사악한 일격 1,234"
    assert hit_text({"event": "SWING_DAMAGE", "amount": 87}) == "근접 공격 87"
    assert hit_text({"event": "SWING_DAMAGE", "spellName": "", "amount": 87}) == "근접 공격 87", "빈 기술 이름"
    assert hit_text({"amount": SECRET}) == "알 수 없는 공격"
    assert hit_text({"spellName": "기습", "amount": 512, "overkill": 200}, True) == "기습 512 (넘침 200)"


def test_first_line_skips_heals():
    death = {"zone": "엘윈 숲", "subzone": "골드샤이어",
             "hits": [{"event": "SPELL_HEAL", "spellName": "빛의 섬광", "amount": 300, "sourceName": "Bram"},
                      {"spellName": "사악한 일격", "amount": 1234, "sourceName": "Arden Vale"}]}
    assert first_line(death) == "|cffcc3333[Death Log]|r 엘윈 숲 · 골드샤이어 · 마지막 공격: 사악한 일격 1,234 (Arden Vale)"
    assert first_line({"zone": "엘윈 숲", "subzone": "엘윈 숲"}) == "|cffcc3333[Death Log]|r 엘윈 숲 · 마지막 공격: 알 수 없음"
    assert first_line({"hits": [{"spellName": "기습", "amount": 5, "sourceName": ""}]}) == \
        "|cffcc3333[Death Log]|r  · 마지막 공격: 기습 5", "빈 때린 사람 이름은 빼고, 지역이 없으면 빈 글"


def test_should_announce():
    assert should_announce({"enemies": [{"name": "Arden"}]})
    assert should_announce({"enemies": [], "hits": [{"sourceGUID": "Player-92-0ABC"}]})
    assert not should_announce({"enemies": [], "hits": [{"sourceGUID": "Creature-0-1-2-3-299-0001"}]})
    assert not should_announce({"enemies": []})
    healed_then_mob = {"enemies": [], "hits": [{"event": "SPELL_PERIODIC_HEAL", "sourceGUID": "Player-92-0DEF"},
                                               {"event": "SWING_DAMAGE", "sourceGUID": "Creature-0-1-2-3-4-5"}]}
    assert not should_announce(healed_then_mob), "파티원 치유 때문에 몹 죽음을 알리면 안 된다"


def test_pick_recap_id():
    current = [{"isLocalPlayer": True, "deathRecapID": 3}, {"isLocalPlayer": False, "deathRecapID": 9},
               {"isLocalPlayer": True, "deathRecapID": 7}, {"isLocalPlayer": True, "deathRecapID": SECRET}]
    assert pick_recap_id([current, []], None) == 7
    assert pick_recap_id([current, []], 7) is None, "지난번 기록은 다시 고르지 않는다"
    assert pick_recap_id([current, [{"isLocalPlayer": True, "deathRecapID": 8}]], 7) == 8, "같으면 다음 세션"
    assert pick_recap_id([[], [{"isLocalPlayer": True, "deathRecapID": 4}]], 3) == 4
    assert pick_recap_id([[], []], None) is None


def test_usable():
    assert usable([{"amount": 10}]) and usable([{"spellName": "기습"}]) and usable([{"timestamp": 5.0}])
    assert not usable([{}]), "칸이 모두 숨김 값이면 옮긴 것이 없다"
    assert not usable([{"spellName": ""}]) and not usable([]) and not usable(None)


def test_fresh_recap_three_clocks():
    clock, stamp, server = 5000.0, 1795700000, 1795700040
    assert is_fresh([{"timestamp": 4998.2}], clock, stamp, server), "GetTime 시각, 방금"
    assert not is_fresh([{"timestamp": 4900.0}], clock, stamp, server), "GetTime 시각, 100초 전 = 지난번 죽음"
    assert is_fresh([{"timestamp": 1795699999.4}], clock, stamp, server), "time() 시각"
    assert is_fresh([{"timestamp": 1795700035}], clock, stamp, server), "PC 시계가 늦어도 서버 시각과 맞으면"
    assert not is_fresh([{"timestamp": 1795699800}], clock, stamp, server), "200초 전 = 지난번 죽음"
    assert is_fresh([{"timestamp": 300.0}], clock, stamp, server), "어느 시계인지 모르면 믿는다"
    assert is_fresh([{"amount": 10}], clock, stamp, server) and is_fresh(None, clock, stamp, server)


if __name__ == "__main__":
    testkit.main(globals())
