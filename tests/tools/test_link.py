"""tools/link.py 시험 (임시 폴더에서 진짜 정션을 만든다. Windows 전용)."""
import os
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import link  # noqa: E402
import testkit  # noqa: E402


def setup_dirs(tmp):
    repo_addons = pathlib.Path(tmp) / "repo" / "addons"
    game_addons = pathlib.Path(tmp) / "game" / "Interface" / "AddOns"
    (repo_addons / "Demo").mkdir(parents=True)
    (repo_addons / "Demo" / "Demo.toc").write_text("## Title: Demo\n", encoding="utf-8")
    (repo_addons / "Demo" / "Demo.lua").write_text("print(1)\n", encoding="utf-8")
    game_addons.mkdir(parents=True)
    return repo_addons, game_addons


def test_link_then_unlink_keeps_repo_files():
    with tempfile.TemporaryDirectory() as tmp:
        repo_addons, game_addons = setup_dirs(tmp)
        message = link.link_addon("Demo", repo_addons, game_addons, "20260101-000000")
        assert "연결" in message, message
        target = game_addons / "Demo"
        assert os.path.isjunction(target), message
        assert (target / "Demo.lua").read_text(encoding="utf-8") == "print(1)\n"
        assert link.state("Demo", repo_addons, game_addons)[0] == "linked"
        link.unlink_addon("Demo", game_addons)
        assert not target.exists()
        assert (repo_addons / "Demo" / "Demo.lua").exists(), "정션을 지웠는데 저장소 파일이 사라짐"


def test_real_folder_is_backed_up_not_deleted():
    with tempfile.TemporaryDirectory() as tmp:
        repo_addons, game_addons = setup_dirs(tmp)
        old = game_addons / "Demo"
        old.mkdir()
        (old / "Demo.lua").write_text("print(0)\n", encoding="utf-8")
        (old / "Demo.toc").write_text("## Title: Demo\n", encoding="utf-8")
        message = link.link_addon("Demo", repo_addons, game_addons, "20260101-000000")
        backup = game_addons.parent / "AddOns_backup_20260101-000000" / "Demo"
        assert (backup / "Demo.lua").read_text(encoding="utf-8") == "print(0)\n", message
        assert "1개" in message, message
        assert os.path.isjunction(game_addons / "Demo")
        link.unlink_addon("Demo", game_addons)


def test_already_linked_is_left_alone():
    with tempfile.TemporaryDirectory() as tmp:
        repo_addons, game_addons = setup_dirs(tmp)
        link.link_addon("Demo", repo_addons, game_addons, "20260101-000000")
        message = link.link_addon("Demo", repo_addons, game_addons, "20260101-000001")
        assert "이미" in message, message
        assert not (game_addons.parent / "AddOns_backup_20260101-000001").exists()
        link.unlink_addon("Demo", game_addons)


def test_unlink_refuses_real_folder():
    with tempfile.TemporaryDirectory() as tmp:
        repo_addons, game_addons = setup_dirs(tmp)
        (game_addons / "Demo").mkdir()
        try:
            link.unlink_addon("Demo", game_addons)
        except link.LinkError:
            pass
        else:
            raise AssertionError("진짜 폴더를 지우려 함")
        assert (game_addons / "Demo").is_dir()


def test_state_reports_missing_and_folder():
    with tempfile.TemporaryDirectory() as tmp:
        repo_addons, game_addons = setup_dirs(tmp)
        assert link.state("Demo", repo_addons, game_addons)[0] == "missing"
        (game_addons / "Demo").mkdir()
        assert link.state("Demo", repo_addons, game_addons)[0] == "folder"


if __name__ == "__main__":
    testkit.main(globals())
