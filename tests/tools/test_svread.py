"""tools/svread.py 시험: SavedVariables 글을 Python 값으로 읽는다."""
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import svread  # noqa: E402
import testkit  # noqa: E402

SAMPLE = '''
DemoDB = {
["log"] = {
{
["kind"] = "aggro",
["text"] = "|cffc69b6d바람|r 어그로!",
["time"] = 1795699684,
}, -- [1]
},
["warnPercent"] = 90,
["ratio"] = 0.25,
["on"] = true,
["off"] = false,
["quote"] = "say \\"hi\\"\\nnext",
[3] = "three",
}
OtherDB = nil
'''


def load_sample():
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / "Demo.lua"
        path.write_text(SAMPLE, encoding="utf-8")
        return svread.load(path)


def test_tables_numbers_and_booleans():
    data = load_sample()
    db = data["DemoDB"]
    assert db["warnPercent"] == 90 and db["ratio"] == 0.25, db
    assert db["on"] is True and db["off"] is False, db
    assert db[3] == "three", db
    assert db["log"][1]["kind"] == "aggro", db["log"]
    assert data["OtherDB"] is None, data


def test_string_escapes():
    assert load_sample()["DemoDB"]["quote"] == 'say "hi"\nnext'


def test_dig_path():
    data = load_sample()
    assert svread.dig(data, "DemoDB.log.1.time") == 1795699684
    assert svread.dig(data, "DemoDB.nothing.here") is None


if __name__ == "__main__":
    testkit.main(globals())
