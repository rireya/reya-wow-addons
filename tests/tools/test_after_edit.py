"""tools/hooks/after_edit.py 시험: Claude가 고친 파일이 애드온 Lua면 그 애드온만 검사하고, 실패하면 종료 코드 2."""
import json
import pathlib
import subprocess
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
HOOK = REPO / "tools" / "hooks" / "after_edit.py"
sys.path.insert(0, str(REPO / "tools"))
import testkit  # noqa: E402

TOC = "## Interface: 16001\n## Title: Demo\n## Version: 1.0.0\n## Notes: x\n## Notes-koKR: x\n## Category: Loot\n\nDemo.lua\n"


def run_hook(file_path, addons_root=None):
    payload = json.dumps({"tool_name": "Edit", "tool_input": {"file_path": str(file_path)}})
    command = [sys.executable, "-I", str(HOOK)]
    if addons_root:
        command += ["--addons", str(addons_root)]
    return subprocess.run(command, input=payload, capture_output=True, text=True, encoding="utf-8")


def write_lf(path, text):
    # write_text는 Windows에서 \n을 CRLF로 바꿔 쓴다. 애드온 파일은 LF여야 해서 newline=""로 쓴다.
    with open(path, "w", encoding="utf-8", newline="") as handle:
        handle.write(text)


def make(root, lua):
    folder = pathlib.Path(root) / "Demo"
    folder.mkdir(parents=True)
    write_lf(folder / "Demo.toc", TOC)
    write_lf(folder / "Demo.lua", lua)
    return folder


def test_outside_addons_is_ignored():
    result = run_hook(REPO / "README.md")
    assert result.returncode == 0, (result.returncode, result.stderr)


def test_good_lua_passes_quietly():
    with tempfile.TemporaryDirectory() as tmp:
        folder = make(tmp, "print(1)\n")
        result = run_hook(folder / "Demo.lua", tmp)
        assert result.returncode == 0, (result.returncode, result.stderr)


def test_broken_lua_returns_2_with_reason():
    with tempfile.TemporaryDirectory() as tmp:
        folder = make(tmp, "local function f()\n  print(UnitNmae('player'))\n")
        result = run_hook(folder / "Demo.lua", tmp)
        assert result.returncode == 2, (result.returncode, result.stderr)
        assert "닫히지 않음" in result.stderr and "UnitNmae" in result.stderr, result.stderr


def test_bad_json_does_not_block():
    result = subprocess.run([sys.executable, "-I", str(HOOK)], input="not json", capture_output=True, text=True,
                            encoding="utf-8")
    assert result.returncode == 0, (result.returncode, result.stderr)


if __name__ == "__main__":
    testkit.main(globals())
