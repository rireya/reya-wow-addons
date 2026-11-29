"""tests/ 아래의 test_*.py를 모두 돌린다.

사용법: python -I tools/run_tests.py [폴더나 파일 ...]   (주지 않으면 tests/ 전체)
  시험마다 따로 `python -I`로 돌리고(stdin 없음), 하나라도 실패하면 종료 코드 1.
  실패한 시험은 출력 끝 20줄을 보여 준다.
"""
import pathlib
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402

TAIL = 20


def collect(args):
    roots = [pathlib.Path(arg) for arg in args] or [common.REPO / "tests"]
    files = []
    for root in roots:
        files += [root] if root.is_file() else sorted(root.rglob("test_*.py"))
    return files


def main(argv):
    common.utf8_stdio()
    files = collect(argv)
    failed = []
    for path in files:
        result = subprocess.run([sys.executable, "-I", str(path)], stdin=subprocess.DEVNULL,
                                capture_output=True, text=True, encoding="utf-8", errors="replace",
                                cwd=common.REPO)
        rel = path.resolve().relative_to(common.REPO).as_posix()
        last = (result.stdout.strip().splitlines() or ["(출력 없음)"])[-1]
        if result.returncode == 0:
            print(f"통과  {rel}  ({last})")
        else:
            failed.append(rel)
            print(f"실패  {rel}")
            output = (result.stdout + result.stderr).strip().splitlines()
            for line in output[-TAIL:]:
                print(f"      {line}")
    print(f"\n시험 파일 {len(files) - len(failed)}/{len(files)} 통과")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
