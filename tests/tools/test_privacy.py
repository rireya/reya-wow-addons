"""tools/privacy_check.py 시험: 이 PC의 저장 파일에서 이름 목록을 만들고, 글에서 찾는다.
여기 나오는 이름은 모두 지어낸 것이다."""
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import privacy_check  # noqa: E402
import testkit  # noqa: E402

LOOT = '''
LootCountDB = {
["session"] = {
["members"] = { ["Arden"] = { ["class"] = "MAGE" }, ["고구마칩"] = { ["class"] = "WARRIOR" } },
["items"] = { { ["owner"] = "Brisa", ["link"] = "[Copper Ore]" } },
["trades"] = { { ["who"] = "Arden", ["name"] = "Arden Vale", ["got"] = 500 } },
},
}
'''
TANK = '''
TankAlertDB = {
["log"] = { { ["kind"] = "aggro", ["text"] = "|cffc69b6d모래|r 어그로!" } },
}
'''
DEATH = '''
DeathLogDB = {
["deaths"] = { {
["zone"] = "엘윈 숲",
["enemies"] = { { ["name"] = "Corvin", ["surname"] = "Ashby", ["class"] = "도적", ["guild"] = "새벽빛" } },
["hits"] = { { ["spellName"] = "사악한 일격", ["sourceName"] = "Mirela" } },
} },
}
'''


def fake_wow(root):
    account = root / "_forever_" / "WTF" / "Account" / "ACCT123"
    (account / "92" / "Haneul-Solis").mkdir(parents=True)
    (account / "SavedVariables").mkdir(parents=True)
    (account / "SavedVariables" / "LootCount.lua").write_text(LOOT, encoding="utf-8")
    (account / "SavedVariables" / "TankAlert.lua").write_text(TANK, encoding="utf-8")
    (account / "SavedVariables" / "DeathLog.lua").write_text(DEATH, encoding="utf-8")
    (root / "_retail_" / "WTF" / "Account" / "ACCT123" / "Azshara" / "통통레야").mkdir(parents=True)


def test_names_from_folders_and_saves():
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        fake_wow(root)
        names = privacy_check.collect_names(root, extra_words=["SecretWord"], allow=set())
        for name in ("ACCT123", "Haneul-Solis", "Haneul", "Solis", "통통레야", "Arden", "고구마칩", "Brisa",
                     "Arden Vale", "모래", "SecretWord", "Corvin Ashby", "Corvin", "Ashby", "Mirela"):
            assert name in names, (name, sorted(names))
        for not_name in ("MAGE", "Copper Ore", "SavedVariables", "92", "Azshara", "엘윈 숲", "새벽빛", "사악한 일격"):
            assert not_name not in names, (not_name, sorted(names))


def test_allow_list_removes_names():
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        fake_wow(root)
        names = privacy_check.collect_names(root, extra_words=[], allow={"Brisa"})
        assert "Brisa" not in names and "Arden" in names, sorted(names)


def test_find_hits_word_boundaries_and_hangul():
    text = "Arden went home\nthe Gardener\n고구마칩을 먹음\nArdent\n"
    hits = privacy_check.find_in_text(text, {"Arden", "고구마칩"})
    assert hits == [(1, "Arden"), (3, "고구마칩")], hits


def test_special_characters_are_literal():
    hits = privacy_check.find_in_text("a.b c+d\n", {"c+d", "x.y"})
    assert hits == [(1, "c+d")], hits


if __name__ == "__main__":
    testkit.main(globals())
