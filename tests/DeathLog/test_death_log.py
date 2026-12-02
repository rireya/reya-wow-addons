"""Death Log 모의: addons/DeathLog/DeathLog.lua의 같은 이름 함수를 같은 갈래로 흉내 낸다.
적 고르기와 순서(SnapshotEnemies), 마지막 공격(KillingHit, HitName), 플레이어 죽음인지(IsPlayerDeath),
죽음 기록 고르기(PickRecapID), 쓸 만한지(Usable), 지난번 기록인지(IsFresh).
흉내 내지 않는 것: 직업 색 칠하기(ClassColored), 기술 번호로 이름 찾기(C_Spell.GetSpellName). 이름은 모두 지어낸 것이다.
2026-11-29 코드 검토 뒤 고침: 빈 기술 이름, 치유 줄 건너뛰기, 레벨 ??, 같은 번호면 다음 세션, 시계 세 가지.
2026-11-30 창(0.2.0): 채팅 줄 흉내를 빼고 HitName, IsPlayerDeath, 적 GUID를 더했다. 창 흉내는 test_window.py."""
import math
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

WINDOW_SECONDS, MAX_ENEMIES = 60, 10
FRESH_SECONDS, RECENT_SECONDS, EPOCH_SECONDS = 30, 3600, 1000000000
SECRET = object()
L = {  # DeathLog.lua의 KO 글과 같아야 한다(test_window.py도 이 표를 쓴다)
    "MELEE": "근접 공격",
    "HEAL": "치유",
    "UNKNOWN_SPELL": "알 수 없는 공격",
    "OVERKILL": "넘침 %s",
    "NO_ENEMY": "근처에서 본 적 플레이어 없음",
    "ON_ME": "나를 노림",
    "KILLER": "죽임",
    "SEEN_AGO": "%d초 전",
    "AGO": "%.1f초",
    "AGO_LONG": "%d초",
    "READING": "죽음 기록을 읽는 중…",
    "HITS_NONE": "죽음 기록을 못 읽었습니다 (%s)",
    "TIP_LEVEL": "레벨 %s",
    "DETAIL_SEEN": "%d초 전에 봄",
    "DETAIL_ON_ME": "%d초 전에 나를 노림",
    "DETAIL_TARGETED": "내가 대상으로 잡음",
    "TIP_KILLER": "죽음 기록의 때린 사람과 같음",
    "LIST_ENEMIES": "적 %d명",
    "LIST_ON_ME": "%s 나를 노림",
    "LIST_NO_ENEMY": "근처 적 없음",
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
            "targeted": e.get("targeted"), "guid": e.get("guid"), "full": full_name(e),
        })
    out.sort(key=lambda e: (e["onMeAgo"] is None, e["onMeAgo"] or 0, e["ago"], e["full"]))
    return out[:MAX_ENEMIES]


def level_text(level):
    return "??" if not isinstance(level, (int, float)) or level <= 0 else str(level)


def is_heal(hit):
    return hit.get("isHeal") is True or (isinstance(hit.get("event"), str) and "_HEAL" in hit["event"])


def killing_hit(death):
    return next((hit for hit in death.get("hits") or [] if not is_heal(hit)), None)


def hit_name(hit):
    """HitName: 기술 이름. 없으면 근접 공격(SWING), 이름 없는 치유는 치유, 그래도 없으면 알 수 없음"""
    name = word(hit.get("spellName"))
    if not name and isinstance(hit.get("event"), str) and "SWING" in hit["event"]:
        name = L["MELEE"]
    if not name and is_heal(hit):
        name = L["HEAL"]
    return name or L["UNKNOWN_SPELL"]


def is_player_death(death):
    """IsPlayerDeath: 근처에 적 플레이어가 있었거나, 마지막 일격(치유가 아닌 첫 줄)의 GUID가 Player나 Pet(사냥꾼 펫)"""
    if death.get("enemies"):
        return True
    hit = killing_hit(death)
    guid = word(hit.get("sourceGUID")) if hit else None
    return guid is not None and guid.startswith(("Player", "Pet"))


def forget_pending(deaths):
    """ForgetPending: 불러올 때 recap이 없는 죽음(재시도 타이머가 사라짐)은 lost"""
    for death in deaths:
        if death.get("recap") is None:
            death["recap"] = "lost"


def counts_by(reads, kind):
    """CountsBy: reads의 "<곳>.<kind>.<이름>.plain" 횟수를 이름별로 더해 "이름 횟수"로, 이름 순"""
    counts = {}
    for key, count in reads.items():
        found = re.search(r"\." + re.escape(kind) + r"\.(.+)\.plain$", key)
        if found:
            counts[found.group(1)] = counts.get(found.group(1), 0) + count
    return sorted(f"{name} {count}" for name, count in counts.items())


def place(death):
    zone = death.get("zone") or ""
    return zone + (" · " + death["subzone"] if death.get("subzone") and death["subzone"] != zone else "")


def pick_recap_id(sessions, last):
    """sessions: [Current의 combatSources, Overall의 combatSources]. 지난번(last)과 같으면 다음 세션을 본다."""
    for sources in sessions:
        best = None
        for src in sources or []:
            rid = src.get("deathRecapID")
            if src.get("isLocalPlayer") and rid is not SECRET and isinstance(rid, (int, float)) and rid > 0:
                best = rid if best is None or rid > best else best
        if best is not None and best != last:
            return best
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


def test_snapshot_keeps_guid():
    picked = snapshot_enemies({"a": enemy("Arden", 99, guid="Player-92-0AAA"), "b": enemy("Bram", 98)}, 100)
    assert picked[0]["guid"] == "Player-92-0AAA" and picked[1]["guid"] is None, picked


def test_level_text():
    assert level_text(60) == "60"
    assert level_text(-1) == "??" and level_text(None) == "??", "레벨을 못 읽거나 해골이면 ??"


def test_hit_names():
    assert hit_name({"spellName": "사악한 일격", "amount": 1234}) == "사악한 일격"
    assert hit_name({"event": "SWING_DAMAGE", "amount": 87}) == "근접 공격"
    assert hit_name({"event": "SWING_DAMAGE", "spellName": ""}) == "근접 공격", "빈 기술 이름"
    assert hit_name({"event": "SPELL_PERIODIC_HEAL", "spellName": ""}) == "치유", "이름 없는 치유"
    assert hit_name({"amount": SECRET}) == "알 수 없는 공격"


def test_is_player_death():
    assert is_player_death({"enemies": [{"name": "Arden"}]})
    assert is_player_death({"enemies": [], "hits": [{"sourceGUID": "Player-92-0ABC"}]})
    assert not is_player_death({"enemies": [], "hits": [{"sourceGUID": "Creature-0-1-2-3-299-0001"}]})
    assert not is_player_death({"enemies": []})
    healed_then_mob = {"enemies": [], "hits": [{"event": "SPELL_PERIODIC_HEAL", "sourceGUID": "Player-92-0DEF"},
                                               {"event": "SWING_DAMAGE", "sourceGUID": "Creature-0-1-2-3-4-5"}]}
    assert not is_player_death(healed_then_mob), "파티원 치유 때문에 몹 죽음을 플레이어 죽음으로 보면 안 된다"
    assert is_player_death({"enemies": [], "hits": [{"sourceGUID": "Pet-0-4372-0-12-0001"}]}), "사냥꾼 펫의 막타"


def test_forget_pending():
    """접속이나 /reload로 재시도 타이머가 사라진 죽음(recap이 없음)은 다시 읽을 수 없어서 lost로 둔다."""
    deaths = [{"at": 3}, {"at": 2, "recap": "ok"}, {"at": 1, "recap": "secret"}]
    forget_pending(deaths)
    assert [d.get("recap") for d in deaths] == ["lost", "ok", "secret"], deaths


def test_counts_by():
    reads = {"world.recapWhy.same.plain": 1, "instance.recapWhy.same.plain": 2, "world.recapWhy.secret.plain": 1,
             "world.error.window.plain": 2, "world.error.recap.secret": 5, "world.enemyName.plain": 9}
    assert counts_by(reads, "recapWhy") == ["same 3", "secret 1"]
    assert counts_by(reads, "error") == ["window 2"], "plain으로 센 것만"
    assert counts_by({}, "error") == []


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
