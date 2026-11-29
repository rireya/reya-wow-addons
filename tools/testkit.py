"""시험 파일이 함께 쓰는 작은 실행기.

시험 파일 맨 위에서 tools 폴더를 sys.path에 넣고(`python -I`는 스크립트 폴더를 넣어 주지 않는다)
`testkit.main(globals())`를 부르면, 이름이 test_로 시작하는 함수를 모두 돌린다.
실패가 하나라도 있으면 종료 코드 1을 낸다.
"""
import sys
import traceback


def main(scope):
    if hasattr(sys.stdout, "reconfigure"):
        sys.stdout.reconfigure(encoding="utf-8")
    tests = [(name, fn) for name, fn in scope.items() if name.startswith("test_") and callable(fn)]
    failed = 0
    for name, fn in tests:
        try:
            fn()
        except Exception:  # noqa: BLE001 - 시험은 어떤 예외든 실패로 본다
            failed += 1
            print(f"FAIL {name}")
            print("    " + traceback.format_exc().strip().replace("\n", "\n    "))
        else:
            print(f"PASS {name}")
    print(f"{len(tests) - failed}/{len(tests)} 통과")
    sys.exit(1 if failed else 0)
