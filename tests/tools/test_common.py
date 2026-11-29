"""tools/common.py 시험: TOC 읽기, XML 따라가기, 애드온 목록, 설정."""
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import common  # noqa: E402
import testkit  # noqa: E402


def make_addon(root, name, toc, files):
    folder = root / name
    folder.mkdir(parents=True)
    (folder / f"{name}.toc").write_text(toc, encoding="utf-8")
    for rel, text in files.items():
        path = folder / rel.replace("\\", "/")
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(text, encoding="utf-8")
    return folder


def test_read_toc_meta_and_files():
    with tempfile.TemporaryDirectory() as tmp:
        folder = make_addon(pathlib.Path(tmp), "Demo",
                            "## Interface: 16001\n## Title: Demo\n## SavedVariables: DemoDB, OtherDB\n"
                            "## SavedVariablesPerCharacter: DemoCharDB\n\n# 주석\nLibs\\Lib\\Lib.lua\nDemo.lua\n",
                            {"Demo.lua": "", "Libs\\Lib\\Lib.lua": ""})
        toc = common.read_toc(folder / "Demo.toc")
        assert toc["meta"]["Interface"] == "16001", toc
        assert toc["meta"]["Title"] == "Demo", toc
        assert toc["files"] == ["Libs\\Lib\\Lib.lua", "Demo.lua"], toc
        assert common.saved_variables(toc) == ["DemoDB", "OtherDB", "DemoCharDB"], toc


def test_lua_files_follow_xml():
    with tempfile.TemporaryDirectory() as tmp:
        folder = make_addon(pathlib.Path(tmp), "Demo", "## Title: Demo\nload.xml\nDemo.lua\n", {
            "load.xml": '<Ui><Script file="A.lua"/><Include file="sub\\inner.xml"/></Ui>',
            "A.lua": "",
            "sub\\inner.xml": '<Ui><Script file="B.lua"/></Ui>',
            "sub\\B.lua": "",
            "Demo.lua": "",
        })
        files = [path.relative_to(folder).as_posix() for path in common.lua_files(folder)]
        assert files == ["A.lua", "sub/B.lua", "Demo.lua"], files


def test_missing_toc_entries():
    with tempfile.TemporaryDirectory() as tmp:
        folder = make_addon(pathlib.Path(tmp), "Demo", "## Title: Demo\nDemo.lua\nGone.lua\n", {"Demo.lua": ""})
        missing = [entry for entry, path in common.toc_entries(folder) if not path.exists()]
        assert missing == ["Gone.lua"], missing


def test_addon_names_need_matching_toc():
    with tempfile.TemporaryDirectory() as tmp:
        root = pathlib.Path(tmp)
        make_addon(root, "Beta", "## Title: B\n", {})
        make_addon(root, "Alpha", "## Title: A\n", {})
        (root / "NoToc").mkdir()
        assert common.addon_names(root) == ["Alpha", "Beta"]


def test_config_defaults_and_roundtrip():
    with tempfile.TemporaryDirectory() as tmp:
        path = pathlib.Path(tmp) / ".local" / "config.json"
        config = common.load_config(path)
        assert config["forever"] == common.DEFAULT_CONFIG["forever"], config
        config["forever"] = "D:/Games/WoW/_forever_"
        common.save_config(config, path)
        again = common.load_config(path)
        assert again["forever"] == "D:/Games/WoW/_forever_", again
        assert common.wow_root(again) == pathlib.Path("D:/Games/WoW"), common.wow_root(again)


if __name__ == "__main__":
    testkit.main(globals())
