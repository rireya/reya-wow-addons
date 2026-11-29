"""Claude Code 훅 (PostToolUse: Edit, Write, MultiEdit).

고친 파일이 addons/<애드온>/ 안의 .lua, .toc, .xml이면 그 애드온만 check.py로 검사한다.
실패하면 이유를 stderr에 쓰고 종료 코드 2를 낸다(Claude에게 그대로 보인다). 그 밖에는 조용히 0이다.
입력은 stdin의 JSON이다(tool_input.file_path). 게임 폴더의 정션 경로로 고쳐도 저장소 경로로 풀어서 본다.
시험용으로 --addons <폴더>를 주면 addons 폴더를 바꾼다.
Python 스크립트로 고친 파일은 이 훅이 보지 못하니, 그때는 python -I tools/check.py를 직접 돌린다.
"""
import json
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parents[1]))  # tools/
import check  # noqa: E402
import common  # noqa: E402

SUFFIXES = {".lua", ".toc", ".xml"}


def addon_folder(file_path, addons):
    path = pathlib.Path(file_path)
    if path.suffix.lower() not in SUFFIXES:
        return None
    try:
        rel = path.resolve().relative_to(pathlib.Path(addons).resolve())
    except (ValueError, OSError):
        return None
    return pathlib.Path(addons) / rel.parts[0] if len(rel.parts) >= 2 else None


def main(argv):
    common.utf8_stdio()
    addons = pathlib.Path(argv[argv.index("--addons") + 1]) if "--addons" in argv else common.ADDONS
    try:
        data = json.loads(sys.stdin.read() or "{}")
    except (json.JSONDecodeError, UnicodeDecodeError):
        return 0
    file_path = (data.get("tool_input") or {}).get("file_path") if isinstance(data, dict) else None
    folder = addon_folder(file_path, addons) if file_path else None
    if folder is None or not common.toc_path(folder).exists():
        return 0
    report = check.check_addon(folder)
    if report.errors:
        print(check.format_report(report), file=sys.stderr)
        print("고친 뒤 python -I tools/check.py 로 다시 확인하세요.", file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
