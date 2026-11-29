"""컴퓨터마다 한 번 돌린다: 게임 경로 설정, 게임 AddOns 폴더를 저장소에 연결, git 훅 폴더 지정.

사용법: python -I tools/setup.py [--forever "<포에버 폴더>"]
  기본 포에버 폴더는 R:/Blizzard/World of Warcraft/_forever_ 이고, 정한 값은 .local/config.json에 남는다
  (노트북처럼 경로가 다르면 --forever로 한 번 주면 된다).
  게임 쪽에 진짜 애드온 폴더가 있으면 지우지 않고 Interface\\AddOns_backup_<날짜시각>\\로 옮긴 뒤 연결한다.
  게임이 켜져 있어도 되지만, 끝난 뒤 게임에서 /reload 해야 저장소 파일을 읽는다.
"""
import pathlib
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402
import link  # noqa: E402


def main(argv):
    common.utf8_stdio()
    if sys.version_info < (3, 12):
        print("Python 3.12 이상이 필요합니다(정션 확인에 os.path.isjunction을 씀).")
        return 2
    config = common.load_config()
    if "--forever" in argv:
        config["forever"] = argv[argv.index("--forever") + 1].replace("\\", "/")
    game = link.game_addons_dir(config)
    if not game.is_dir():
        print(f"게임 AddOns 폴더가 없음: {game}\n포에버 폴더를 알려 주세요: python -I tools/setup.py --forever \"<경로>\"")
        return 2
    common.save_config(config)
    print(f"설정: {common.CONFIG_PATH.relative_to(common.REPO)} (forever = {config['forever']})")

    when, failed = link.stamp(), False
    for name in common.addon_names():
        try:
            print(link.link_addon(name, common.ADDONS, game, when))
        except (link.LinkError, OSError) as error:
            failed = True
            print(f"{name}: {error}")

    subprocess.run(["git", "config", "core.hooksPath", "tools/githooks"], cwd=common.REPO, check=True)
    print("git 훅 폴더: tools/githooks (커밋 전에 이름 검사와 check.py가 돈다)")
    print("게임에서 /reload 하면 저장소의 애드온을 읽습니다.")
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
