"""게임 AddOns 폴더와 저장소 addons/를 정션으로 잇는다. 저장소가 원본이다.

사용법:
  python -I tools/link.py status             연결 상태를 본다(모두 연결됐으면 종료 코드 0)
  python -I tools/link.py link [애드온 ...]   잇는다(주지 않으면 모두)
      게임 쪽에 진짜 폴더가 있으면 저장소와 다른 파일 수를 알리고, Interface\\AddOns_backup_<날짜시각>\\로
      옮긴 뒤 잇는다. 아무것도 지우지 않는다.
  python -I tools/link.py unlink <애드온>     정션만 지운다(저장소 파일은 그대로)

주의: 게임 쪽 정션을 탐색기 삭제, rm -r, Remove-Item -Recurse로 지우지 말 것. 저장소 파일까지 지워질 수 있다.
게임 경로는 .local/config.json의 forever(tools/setup.py가 만든다).
"""
import datetime
import hashlib
import os
import pathlib
import shutil
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402

LABELS = {"linked": "연결됨", "other": "확인 필요", "folder": "진짜 폴더", "missing": "없음"}


class LinkError(Exception):
    pass


def game_addons_dir(config=None):
    return common.forever_path(config) / "Interface" / "AddOns"


def stamp():
    return datetime.datetime.now().strftime("%Y%m%d-%H%M%S")


def _same(a, b):
    try:
        return os.path.samefile(a, b)
    except OSError:
        return False


def state(name, addons, game):
    """('linked' | 'other' | 'folder' | 'missing', 설명)"""
    path = pathlib.Path(game) / name
    if os.path.isjunction(path) or path.is_symlink():
        target = pathlib.Path(os.path.realpath(path))
        if _same(target, pathlib.Path(addons) / name):
            return "linked", f"→ {target}"
        return "other", f"→ {target} (저장소가 아닌 곳을 가리킴)"
    if path.is_dir():
        return "folder", "(저장소와 잇지 않은 진짜 폴더)"
    if path.exists():
        return "other", "(폴더가 아닌 파일)"
    return "missing", ""


def _digests(folder):
    folder = pathlib.Path(folder)
    return {path.relative_to(folder).as_posix(): hashlib.sha256(path.read_bytes()).hexdigest()
            for path in folder.rglob("*") if path.is_file()}


def differing_files(a, b):
    first, second = _digests(a), _digests(b)
    return sorted(key for key in set(first) | set(second) if first.get(key) != second.get(key))


def make_junction(link_path, target):
    result = subprocess.run(["cmd", "/c", "mklink", "/J", str(link_path), str(target)], capture_output=True)
    if result.returncode != 0 or not os.path.isjunction(link_path):
        output = (result.stdout + result.stderr).decode("cp949", errors="replace").strip()
        raise LinkError(f"정션을 만들지 못함: {link_path} → {target}\n{output}")


def link_addon(name, addons, game, when):
    addons, game = pathlib.Path(addons), pathlib.Path(game)
    source = addons / name
    if not source.is_dir():
        raise LinkError(f"{name}: 저장소에 없는 애드온")
    kind, detail = state(name, addons, game)
    path = game / name
    if kind == "linked":
        return f"{name}: 이미 연결됨 {detail}"
    if kind == "other":
        raise LinkError(f"{name}: 손대지 않음 {detail}. 직접 확인해 주세요.")
    note = ""
    if kind == "folder":
        changed = differing_files(path, source)
        backup = game.parent / f"AddOns_backup_{when}" / name
        backup.parent.mkdir(parents=True, exist_ok=True)
        shutil.move(str(path), str(backup))
        note = f"\n  원래 폴더는 {backup}로 옮김 (저장소와 다른 파일 {len(changed)}개)"
    make_junction(path, source)
    return f"{name}: 연결함 → {source}{note}"


def unlink_addon(name, game):
    path = pathlib.Path(game) / name
    if not os.path.isjunction(path):
        raise LinkError(f"{name}: 정션이 아니라서 지우지 않음 ({path})")
    os.rmdir(path)  # 정션만 지운다. 가리키던 저장소 폴더는 그대로다.
    return f"{name}: 연결을 풀었음 (저장소 파일은 그대로)"


def main(argv):
    common.utf8_stdio()
    command, names = (argv[0], argv[1:]) if argv else ("status", [])
    game = game_addons_dir()
    if not game.is_dir():
        print(f"게임 AddOns 폴더가 없음: {game}\n먼저 python -I tools/setup.py --forever \"<포에버 폴더>\"")
        return 2
    all_names = common.addon_names()
    if command == "status":
        states = {name: state(name, common.ADDONS, game) for name in all_names}
        for name, (kind, detail) in states.items():
            print(f"{name}: {LABELS[kind]} {detail}".rstrip())
        return 0 if all(kind == "linked" for kind, _ in states.values()) else 1
    if command == "link":
        when, failed = stamp(), False
        for name in names or all_names:
            try:
                print(link_addon(name, common.ADDONS, game, when))
            except (LinkError, OSError) as error:
                failed = True
                print(f"{name}: {error}")
        return 1 if failed else 0
    if command == "unlink" and len(names) == 1:
        try:
            print(unlink_addon(names[0], game))
        except LinkError as error:
            print(error)
            return 1
        return 0
    print(__doc__)
    return 2


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
