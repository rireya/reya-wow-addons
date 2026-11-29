"""tools/package.py 시험: 버전 붙은 zip에 게임 파일만 들어가는지, 버전과 검사가 막는지."""
import pathlib
import sys
import tempfile
import zipfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import package  # noqa: E402
import testkit  # noqa: E402

TOC = "## Interface: 16001\n## Title: Demo\n## Version: 1.2.3\n## Notes: x\n## Notes-koKR: x\n## Category: Loot\n\nDemo.lua\n"


def make(root, toc=TOC, lua="print(1)\n"):
    folder = pathlib.Path(root) / "addons" / "Demo"
    (folder / "media").mkdir(parents=True)
    (folder / "__pycache__").mkdir()
    (folder / "Demo.toc").write_text(toc, encoding="utf-8")
    (folder / "Demo.lua").write_text(lua, encoding="utf-8")
    (folder / "CHANGELOG.md").write_text("## 1.2.3\n", encoding="utf-8")
    (folder / "media" / "icon.tga").write_bytes(b"\0\1")
    (folder / ".hidden").write_text("x", encoding="utf-8")
    (folder / "__pycache__" / "x.pyc").write_bytes(b"\0")
    return folder.parent


def test_zip_has_versioned_name_and_game_files_only():
    with tempfile.TemporaryDirectory() as tmp:
        addons = make(tmp)
        path = package.package("Demo", addons, pathlib.Path(tmp) / "dist", run_check=False)
        assert path.name == "Demo-1.2.3.zip", path
        with zipfile.ZipFile(path) as archive:
            names = sorted(archive.namelist())
        assert names == ["Demo/CHANGELOG.md", "Demo/Demo.lua", "Demo/Demo.toc", "Demo/media/icon.tga"], names


def test_missing_version_stops():
    with tempfile.TemporaryDirectory() as tmp:
        addons = make(tmp, toc=TOC.replace("## Version: 1.2.3\n", ""))
        try:
            package.package("Demo", addons, pathlib.Path(tmp) / "dist", run_check=False)
        except package.PackageError as error:
            assert "Version" in str(error), error
        else:
            raise AssertionError("버전 없이 zip이 만들어짐")


def test_failed_check_stops():
    with tempfile.TemporaryDirectory() as tmp:
        addons = make(tmp, lua="local function f()\n")
        try:
            package.package("Demo", addons, pathlib.Path(tmp) / "dist", run_check=True)
        except package.PackageError as error:
            assert "검사" in str(error), error
        else:
            raise AssertionError("검사 실패인데 zip이 만들어짐")
        assert not (pathlib.Path(tmp) / "dist").exists()


if __name__ == "__main__":
    testkit.main(globals())
