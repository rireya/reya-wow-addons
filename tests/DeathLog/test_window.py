"""Death Log 창 모의: addons/DeathLog/Window.lua의 같은 이름 함수를 같은 갈래로 흉내 낸다(이름은 snake_case).
휠 넘기기(Step), 시각·피해 글(AgoText, AmountText), 공격 이름 칸(HitLabel), 죽인 사람 찾기(KillerIndex),
적 줄 칸(EnemyStatus, EnemyInfo), 창 높이(WindowHeight), 안내 글(HitsNote), 뜨는 조건(OpensAtDeath,
OpensAfterRecap), 툴팁 줄(EnemyTipLines), 메뉴 글(DeathLabel, MenuLabel, EnemySummary).
흉내 내지 않는 것: 창 그리기, 직업 색 칠하기. 기록 쪽 도우미는 test_death_log.py의 것을 쓴다. 이름은 모두 지어낸 것이다."""
import math
import pathlib
import sys
import time

HERE = pathlib.Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parents[1] / "tools"))
sys.path.insert(0, str(HERE))
import testkit  # noqa: E402
import test_death_log as base  # noqa: E402

SECRET = base.SECRET
L = base.L
TOP, SECTION, ROW, GAP, BOTTOM = 52, 20, 18, 12, 10  # Window.lua와 같아야 한다
MAX_HIT_ROWS, LONG_AGO = 5, 99.95


# --- Window.lua와 같은 갈래 ---
def step(index, delta, count):
    """Step: 휠 위(+1)는 새것(번호가 작아짐), 아래(-1)는 옛것. 끝에서 멈춘다."""
    if count == 0:
        return None
    return min(max((index or 1) - delta, 1), count)


def ago_text(hit, newest):
    """AgoText: 죽기 몇 초 전인지(가장 새 줄 시각에서 뺀다. 단위는 초)"""
    stamp = hit.get("timestamp")
    if not isinstance(stamp, (int, float)) or not isinstance(newest, (int, float)):
        return None
    ago = max(newest - stamp, 0)
    if ago >= LONG_AGO:
        return L["AGO_LONG"] % math.floor(ago + 0.5)
    return L["AGO"] % ago


def amount_text(hit):
    amount = hit.get("amount")
    if not isinstance(amount, (int, float)):
        return None
    return ("+" if base.is_heal(hit) else "-") + base.commas(abs(amount))


def hit_label(hit, killing):
    """HitLabel: 기술 이름, 마지막 일격이면 넘친 피해, 때린 사람 이름이 읽히면 그 이름"""
    text = base.hit_name(hit)
    overkill = hit.get("overkill")
    if killing and isinstance(overkill, (int, float)) and overkill > 0:
        text += " (" + L["OVERKILL"] % base.commas(overkill) + ")"
    source = base.word(hit.get("sourceName"))
    if source:
        text += " · " + source
    return text


def killer_index(death):
    """KillerIndex: 마지막 일격의 때린 사람과 GUID나 "이름 성"이 같은 근처 적의 번호(1부터)"""
    hit = base.killing_hit(death)
    if not hit:
        return None
    guid, source = base.word(hit.get("sourceGUID")), base.word(hit.get("sourceName"))
    if not (guid or source):
        return None
    for index, e in enumerate(death.get("enemies") or [], start=1):
        if (guid and e.get("guid") == guid) or (source and source == base.full_name(e)):
            return index
    return None


def enemy_status(e, is_killer):
    """EnemyStatus: 오른쪽 칸 글과 붉게 칠할지"""
    parts = ([L["KILLER"]] if is_killer else []) + ([L["ON_ME"]] if e.get("onMeAgo") is not None else [])
    if parts:
        return " · ".join(parts), True
    return L["SEEN_AGO"] % (e.get("ago") or 0), False


def enemy_info(e):
    parts = ([e["class"]] if e.get("class") else []) + [base.level_text(e.get("level"))]
    if e.get("guild"):
        parts.append("<" + e["guild"] + ">")
    return " ".join(parts)


def window_height(hit_count, enemy_count):
    return TOP + SECTION + max(hit_count, 1) * ROW + GAP + SECTION + max(enemy_count, 1) * ROW + BOTTOM


def hits_note(death):
    """HitsNote: 공격 줄 대신 보일 안내(읽는 중이거나, 못 읽은 까닭). 다 읽은(ok) 줄이 있으면 None"""
    if death.get("recap") == "ok" and death.get("hits"):
        return None
    if death.get("recap") is None:
        return L["READING"]
    return L["HITS_NONE"] % death["recap"]


def hit_rows(death):
    """HitRows: 그릴 공격 줄 수(안내를 보이면 0). 창 높이도 이 수로 잰다."""
    if hits_note(death) is not None:
        return 0
    return min(len(death.get("hits") or []), MAX_HIT_ROWS)


def opens_at_death(death, notify):
    return notify is True and len(death.get("enemies") or []) > 0


def opens_after_recap(death, notify, already, newest):
    return notify is True and not already and newest and base.is_player_death(death)


class Window:
    """Window.lua의 창 상태(보임, 보이는 죽음 shown, 띄운 죽음 opened)와
    Open, OnDeathSaved, OnRecapDone, ToggleWindow, Refresh(보던 죽음이 없으면 가장 새것)"""

    def __init__(self, deaths, notify=True):
        self.deaths, self.notify = deaths, notify
        self.visible, self.shown, self.opened = False, None, set()

    def refresh(self):
        if not self.visible:
            return
        if not any(death is self.shown for death in self.deaths):
            self.shown = self.deaths[0] if self.deaths else None

    def open(self, death):
        self.shown = death
        if death is not None:
            self.opened.add(id(death))
        self.visible = True
        self.refresh()

    def on_death_saved(self, death):
        if opens_at_death(death, self.notify):
            self.open(death)
        else:
            self.refresh()

    def on_recap_done(self, death):
        if self.visible and self.shown is death:
            self.refresh()
        elif opens_after_recap(death, self.notify, id(death) in self.opened,
                               bool(self.deaths) and self.deaths[0] is death):
            self.open(death)

    def toggle(self):
        if self.visible:
            self.visible = False
        else:
            self.open(self.deaths[0] if self.deaths else None)


def enemy_tip_lines(e, is_killer):
    """EnemyTipLines: (글, 색 이름). class는 직업 색으로 칠한다."""
    lines = [(base.full_name(e), "class")]
    who = ([e["race"]] if e.get("race") else []) + ([e["class"]] if e.get("class") else [])
    who.append(L["TIP_LEVEL"] % base.level_text(e.get("level")))
    lines.append((" · ".join(who), "white"))
    if e.get("guild"):
        lines.append(("<" + e["guild"] + ">", "guild"))
    lines.append((L["DETAIL_SEEN"] % (e.get("ago") or 0), "gray"))
    if e.get("onMeAgo") is not None:
        lines.append((L["DETAIL_ON_ME"] % e["onMeAgo"], "red"))
    if e.get("targeted"):
        lines.append((L["DETAIL_TARGETED"], "gray"))
    if is_killer:
        lines.append((L["TIP_KILLER"], "red"))
    return lines


def death_label(death):
    when = time.strftime("%m/%d %H:%M", time.localtime(death["at"]))
    where = base.place(death)
    return when + (" · " + where if where else "")


def enemy_summary(death):
    enemies = death.get("enemies") or []
    if not enemies:
        return L["LIST_NO_ENEMY"]
    text = L["LIST_ENEMIES"] % len(enemies)
    if enemies[0].get("onMeAgo") is not None:
        text += ", " + L["LIST_ON_ME"] % base.full_name(enemies[0])
    return text


def menu_label(index, death):
    return f"{index}. " + death_label(death) + " · " + enemy_summary(death)


# --- 시험 ---
def test_step_wheel():
    assert step(1, 1, 5) == 1, "위로 굴리면 새것: 1에서 멈춘다"
    assert step(1, -1, 5) == 2, "아래로 굴리면 옛것"
    assert step(5, -1, 5) == 5, "끝에서 멈춘다"
    assert step(3, 1, 5) == 2
    assert step(None, -1, 3) == 2, "번호를 모르면 1에서 센다"
    assert step(1, -1, 0) is None, "기록이 없으면 없다"


def test_ago_text():
    assert ago_text({"timestamp": 103.8}, 105.0) == "1.2초"
    assert ago_text({"timestamp": 105.0}, 105.0) == "0.0초"
    assert ago_text({"timestamp": 106.0}, 105.0) == "0.0초", "음수는 0"
    assert ago_text({}, 105.0) is None and ago_text({"timestamp": 1.0}, None) is None
    assert ago_text({"timestamp": SECRET}, 105.0) is None
    assert ago_text({"timestamp": 1796128104.634 - 123.4}, 1796128104.634) == "123초", "100초부터는 정수(칸 44)"
    assert ago_text({"timestamp": 5.0}, 104.97) == "100초", "99.95부터 반올림하면 100.0이라 정수로"


def test_amount_text():
    assert amount_text({"amount": 1234}) == "-1,234"
    assert amount_text({"amount": 800, "event": "SPELL_HEAL"}) == "+800"
    assert amount_text({"amount": -50}) == "-50", "음수로 와도 피해는 - 하나"
    assert amount_text({"amount": SECRET}) is None and amount_text({}) is None


def test_hit_label():
    assert hit_label({"spellName": "사악한 일격", "overkill": 320}, True) == "사악한 일격 (넘침 320)"
    assert hit_label({"spellName": "사악한 일격", "overkill": 320}, False) == "사악한 일격", "넘침은 마지막 일격에만"
    assert hit_label({"spellName": "기습", "overkill": 0}, True) == "기습"
    assert hit_label({"spellName": "기습", "sourceName": "Arden Vale"}, False) == "기습 · Arden Vale"
    assert hit_label({"event": "SWING_DAMAGE", "spellName": "", "sourceName": ""}, True) == "근접 공격"
    assert hit_label({"event": "SPELL_HEAL", "spellName": ""}, False) == "치유"


def test_killer_index():
    enemies = [{"name": "Jiho", "guid": "Player-92-0AAA"},
               {"name": "Arden", "surname": "Vale", "guid": "Player-92-0BBB"}]
    by_guid = {"enemies": enemies, "hits": [{"spellName": "기습", "sourceGUID": "Player-92-0BBB"}]}
    assert killer_index(by_guid) == 2
    by_name = {"enemies": enemies, "hits": [{"spellName": "기습", "sourceName": "Arden Vale"}]}
    assert killer_index(by_name) == 2
    healed = {"enemies": enemies, "hits": [{"event": "SPELL_HEAL", "sourceGUID": "Player-92-0AAA"},
                                           {"spellName": "기습", "sourceGUID": "Player-92-0BBB"}]}
    assert killer_index(healed) == 2, "치유한 사람은 죽인 사람이 아니다"
    assert killer_index({"enemies": enemies, "hits": [{"spellName": "기습"}]}) is None
    assert killer_index({"enemies": enemies, "hits": [{"sourceGUID": "Creature-0-1-2-3-4-5"}]}) is None
    assert killer_index({"enemies": enemies, "hits": [{"sourceGUID": SECRET, "sourceName": SECRET}]}) is None
    assert killer_index({"enemies": [{"name": "Jiho"}], "hits": [{"sourceName": "Jiho Kim"}]}) is None
    assert killer_index({"enemies": [], "hits": []}) is None and killer_index({"enemies": []}) is None


def test_enemy_status():
    assert enemy_status({"onMeAgo": 3, "ago": 1}, True) == ("죽임 · 나를 노림", True)
    assert enemy_status({"onMeAgo": 3, "ago": 1}, False) == ("나를 노림", True)
    assert enemy_status({"ago": 12}, True) == ("죽임", True)
    assert enemy_status({"ago": 12}, False) == ("12초 전", False)
    assert enemy_status({}, False) == ("0초 전", False)


def test_enemy_info():
    assert enemy_info({"class": "도적", "level": 60, "guild": "새벽빛"}) == "도적 60 <새벽빛>"
    assert enemy_info({"class": "전사"}) == "전사 ??"
    assert enemy_info({"level": -1}) == "??"


def test_window_height():
    assert window_height(0, 0) == window_height(1, 1) == 150, "빈 구역도 안내 한 줄"
    assert window_height(5, 10) == 384
    assert window_height(3, 0) == 186


def test_hits_note():
    assert hits_note({"recap": "ok", "hits": [{"amount": 1}]}) is None
    assert hits_note({}) == "죽음 기록을 읽는 중…"
    assert hits_note({"recap": "noEntry"}) == "죽음 기록을 못 읽었습니다 (noEntry)"
    assert hits_note({"recap": "secret", "hits": []}) == "죽음 기록을 못 읽었습니다 (secret)"
    assert hits_note({"recap": "secret", "hits": [{}, {"event": "SWING_DAMAGE"}]}) == \
        "죽음 기록을 못 읽었습니다 (secret)", "숨김 칸만 있던 줄은 '알 수 없는 공격'으로 늘어놓지 않는다"
    assert hits_note({"recap": "lost"}) == "죽음 기록을 못 읽었습니다 (lost)"


def test_hit_rows():
    seven = [{"amount": n} for n in range(7)]
    assert hit_rows({"recap": "ok", "hits": seven}) == 5
    assert hit_rows({"recap": "ok", "hits": seven[:2]}) == 2
    assert hit_rows({"recap": "secret", "hits": [{}]}) == 0, "안내 한 줄만"
    assert hit_rows({}) == 0


def test_opens_at_death():
    assert opens_at_death({"enemies": [{"name": "Arden"}]}, True)
    assert not opens_at_death({"enemies": [{"name": "Arden"}]}, False), "설정을 끄면 안 뜬다"
    assert not opens_at_death({"enemies": []}, True)


def test_opens_after_recap():
    player = {"enemies": [], "hits": [{"spellName": "기습", "sourceGUID": "Player-92-0AAA"}]}
    mob = {"enemies": [], "hits": [{"event": "SWING_DAMAGE", "sourceGUID": "Creature-0-1-2-3-4-5"}]}
    assert opens_after_recap(player, True, False, True)
    assert not opens_after_recap(player, True, True, True), "이미 띄웠으면(닫았어도) 다시 띄우지 않는다"
    assert not opens_after_recap(player, False, False, True)
    assert not opens_after_recap(mob, True, False, True), "몹에게 죽으면 기록만"
    assert opens_after_recap({"enemies": [{"name": "Arden"}]}, True, False, True)
    assert not opens_after_recap(player, True, False, False), "그사이 또 죽었으면 옛 죽음으로 바꾸지 않는다"


# --- 창이 뜨고 바뀌는 흐름 (Open, OnDeathSaved, OnRecapDone, ToggleWindow, Refresh) ---
def died(enemies=(), guid=None):
    """새 죽음 하나(기록은 아직 읽는 중). guid: 죽음 기록이 들어올 때 마지막 일격의 GUID"""
    return {"at": 0, "enemies": list(enemies), "killer": guid}


def recap_done(window, death):
    death["recap"] = "ok"
    death["hits"] = [{"spellName": "기습", "amount": 100, "sourceGUID": death["killer"]}]
    window.on_recap_done(death)


def test_flow_opens_at_death_then_redraws():
    deaths = []
    window = Window(deaths)
    a = died([{"name": "Arden"}], "Player-92-0AAA")
    deaths.insert(0, a)
    window.on_death_saved(a)
    assert window.visible and window.shown is a
    recap_done(window, a)
    assert window.visible and window.shown is a


def test_flow_closed_death_is_not_reopened():
    deaths = []
    window = Window(deaths)
    a = died([{"name": "Arden"}], "Player-92-0AAA")
    deaths.insert(0, a)
    window.on_death_saved(a)
    window.toggle()
    recap_done(window, a)
    assert not window.visible


def test_flow_opened_by_hand_counts_as_opened():
    deaths = []
    window = Window(deaths)
    b = died([], "Player-92-0BBB")
    deaths.insert(0, b)
    window.on_death_saved(b)
    assert not window.visible, "근처 적이 없으면 죽자마자 뜨지 않는다"
    window.toggle()
    assert window.visible and window.shown is b, "/죽음으로 열면 가장 새 죽음"
    window.toggle()
    recap_done(window, b)
    assert not window.visible, "본 뒤 닫은 죽음은 기록이 들어와도 다시 띄우지 않는다"


def test_flow_player_killer_opens_after_recap():
    deaths = []
    window = Window(deaths)
    b = died([], "Player-92-0BBB")
    deaths.insert(0, b)
    window.on_death_saved(b)
    recap_done(window, b)
    assert window.visible and window.shown is b


def test_flow_mob_death_keeps_the_view():
    a = died([{"name": "Arden"}], "Player-92-0AAA")
    deaths = [a]
    window = Window(deaths)
    window.on_death_saved(a)
    mob = died([], "Creature-0-1-2-3-4-5")
    deaths.insert(0, mob)
    window.on_death_saved(mob)
    recap_done(window, mob)
    assert window.visible and window.shown is a, "번호만 밀리고 보던 죽음은 그대로"


def test_flow_notify_off_never_opens():
    deaths = []
    window = Window(deaths, notify=False)
    a = died([{"name": "Arden"}], "Player-92-0AAA")
    deaths.insert(0, a)
    window.on_death_saved(a)
    recap_done(window, a)
    assert not window.visible


def test_flow_late_recap_of_older_death_keeps_newer():
    deaths = []
    window = Window(deaths)
    a = died([], "Player-92-0AAA")
    deaths.insert(0, a)
    window.on_death_saved(a)
    b = died([{"name": "Bram"}], "Player-92-0BBB")
    deaths.insert(0, b)
    window.on_death_saved(b)
    recap_done(window, a)
    assert window.visible and window.shown is b, "부활해서 또 죽었으면 늦게 온 옛 기록이 새 죽음을 밀어내지 않는다"


def test_flow_wheeled_away_is_not_pulled_back():
    old = died([], "Creature-0-1-2-3-4-5")
    deaths = [old]
    window = Window(deaths)
    a = died([{"name": "Arden"}], "Player-92-0AAA")
    deaths.insert(0, a)
    window.on_death_saved(a)
    window.shown = old
    recap_done(window, a)
    assert window.shown is old


def test_flow_trimmed_death_falls_back_to_newest():
    a, b = died(), died()
    deaths = [a, b]
    window = Window(deaths)
    window.open(b)
    deaths.pop()
    window.refresh()
    assert window.shown is a
    deaths.clear()
    window.refresh()
    assert window.shown is None, "기록이 없으면 빈 창"


def test_enemy_tip_lines():
    e = {"name": "Arden", "surname": "Vale", "race": "인간", "class": "도적", "level": 60, "guild": "새벽빛",
         "ago": 4, "onMeAgo": 6, "targeted": True}
    assert enemy_tip_lines(e, True) == [
        ("Arden Vale", "class"), ("인간 · 도적 · 레벨 60", "white"), ("<새벽빛>", "guild"),
        ("4초 전에 봄", "gray"), ("6초 전에 나를 노림", "red"), ("내가 대상으로 잡음", "gray"),
        ("죽음 기록의 때린 사람과 같음", "red")]
    assert enemy_tip_lines({"name": "Jiho", "ago": 12}, False) == [
        ("Jiho", "class"), ("레벨 ??", "white"), ("12초 전에 봄", "gray")]


def test_death_and_menu_labels():
    at = 1795700000
    when = time.strftime("%m/%d %H:%M", time.localtime(at))
    death = {"at": at, "zone": "엘윈 숲", "subzone": "골드샤이어",
             "enemies": [{"name": "Arden", "surname": "Vale", "onMeAgo": 3}, {"name": "Jiho"}, {"name": "Bram"}]}
    assert death_label(death) == when + " · 엘윈 숲 · 골드샤이어"
    assert death_label({"at": at}) == when, "지역을 모르면 때만"
    assert menu_label(1, death) == "1. " + when + " · 엘윈 숲 · 골드샤이어 · 적 3명, Arden Vale 나를 노림"
    assert enemy_summary({"enemies": []}) == "근처 적 없음"
    assert enemy_summary({"enemies": [{"name": "Jiho"}]}) == "적 1명"


if __name__ == "__main__":
    testkit.main(globals())
