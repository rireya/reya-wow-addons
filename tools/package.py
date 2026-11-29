"""애드온을 버전 붙은 zip으로 묶는다(다른 사람에게 주거나 깃허브 릴리스에 올릴 때).

사용법: python -I tools/package.py <애드온 ...|--all>
  먼저 check.py로 검사하고, 실패하면 만들지 않는다. TOC에 ## Version이 있어야 한다.
  결과: dist/<애드온>-<버전>.zip (안에 <애드온>/ 폴더). 점(.)으로 시작하는 파일과 __pycache__는 뺀다.
  dist/는 커밋하지 않는다.
"""
import pathlib
import sys
import zipfile

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import check  # noqa: E402
import common  # noqa: E402


class PackageError(Exception):
    pass


def _included(rel):
    return not any(part.startswith(".") or part == "__pycache__" for part in rel.parts)


def package(name, addons=common.ADDONS, dist=common.REPO / "dist", run_check=True):
    folder = pathlib.Path(addons) / name
    toc = common.read_toc(common.toc_path(folder))
    version = toc["meta"].get("Version")
    if not version:
        raise PackageError(f"{name}: TOC에 ## Version이 없음")
    if run_check:
        report = check.check_addon(folder)
        if report.errors:
            raise PackageError(f"{name}: 검사 실패라서 만들지 않음\n" + check.format_report(report))
    dist = pathlib.Path(dist)
    dist.mkdir(parents=True, exist_ok=True)
    target = dist / f"{name}-{version}.zip"
    files = sorted(path for path in folder.rglob("*") if path.is_file() and _included(path.relative_to(folder)))
    with zipfile.ZipFile(target, "w", zipfile.ZIP_DEFLATED) as archive:
        for path in files:
            archive.write(path, f"{name}/{path.relative_to(folder).as_posix()}")
    return target


def main(argv):
    common.utf8_stdio()
    if not argv:
        print(__doc__)
        return 2
    names = common.addon_names() if argv == ["--all"] else check.resolve(argv)
    failed = False
    for name in names:
        try:
            path = package(name)
        except PackageError as error:
            failed = True
            print(error)
        else:
            print(f"{name}: {path.relative_to(common.REPO).as_posix()} ({path.stat().st_size:,} 바이트)")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
