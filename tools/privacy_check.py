"""공개 저장소에 실제 이름(파티원, 내 캐릭터, 계정)이 들어가지 않게 검사한다.

사용법: python -I tools/privacy_check.py [--staged | --all]   (기본 --all)
  --staged  git에 올려 둔(git add) 파일만 본다. 커밋 전 훅(tools/githooks/pre-commit)이 쓴다.
  --all     저장소의 모든 글 파일을 본다(.gitignore로 빠진 .local, dist 제외).

이름 목록은 이 PC에서 그때그때 만들고, 어디에도 쓰지 않는다.
  - WoW 폴더(_forever_, _retail_)의 WTF 계정 폴더 이름, 캐릭터 폴더 이름과 그 조각('-'로 나눈 2글자 이상)
  - 포에버 저장 파일
    - LootCountDB: members의 키, owner, who, by, winner, playerName 값, 사람 표(members, players, trades,
      claims, winner) 안의 name, key 값
    - TankAlertDB: 기록 글의 |cff……이름|r
    - DeathLogDB: 죽을 때 근처에 있던 적의 이름과 성, 죽음 기록의 sourceName(GUID가 플레이어나 펫이거나 없을 때.
      몹 이름은 사람 이름이 아니고, 흔한 낱말이 공개 파일에서 걸린다)
  - .local/private-words.txt (한 줄에 하나, # 뒤는 주석)
빼는 이름:
  - tools/privacy_allow.txt: 공개해도 되는 지어낸 이름
  - .local/privacy-allow.txt: 흔한 낱말과 겹치는 진짜 이름(공개 파일에 두면 안 된다)
영어 이름은 단어 경계에서 대소문자를 가려 찾고, 한글 이름은 그냥 들어 있는지 본다.
걸린 곳이 있으면 '파일:줄: 이름'을 보여 주고 종료 코드 1.
"""
import pathlib
import re
import subprocess
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402
import svread  # noqa: E402

FLAVORS = ("_forever_", "_retail_")
MIN_LENGTH = 2
PERSON_FIELDS = {"owner", "who", "by", "winner", "playerName"}
PERSON_TABLES = {"members", "players", "trades", "claims", "nextClaims", "winner"}
INNER_FIELDS = {"name", "key"}
COLORED = re.compile(r"\|c[0-9a-fA-F]{8}(.+?)\|r")
ALLOW_FILE = pathlib.Path(__file__).with_name("privacy_allow.txt")
LOCAL_ALLOW = common.LOCAL / "privacy-allow.txt"
LOCAL_WORDS = common.LOCAL / "private-words.txt"


def read_words(path):
    path = pathlib.Path(path)
    if not path.exists():
        return []
    words = (line.split("#", 1)[0].strip() for line in path.read_text(encoding="utf-8").splitlines())
    return [word for word in words if word]


def _with_parts(name):
    parts = [part for part in re.split(r"[-\s]+", name) if len(part) >= MIN_LENGTH]
    return {name, *parts} if len(parts) > 1 else {name}


def _folder_names(wow_root):
    names = set()
    for flavor in FLAVORS:
        accounts = pathlib.Path(wow_root) / flavor / "WTF" / "Account"
        if not accounts.is_dir():
            continue
        for account in accounts.iterdir():
            if not account.is_dir() or account.name == "SavedVariables":
                continue
            names.add(account.name)
            for realm in account.iterdir():
                if not realm.is_dir() or realm.name == "SavedVariables":
                    continue
                for character in realm.iterdir():
                    if character.is_dir() and character.name != "SavedVariables":
                        names |= _with_parts(character.name)
    return names


def _walk_loot(value, names, inside=False):
    if not isinstance(value, dict):
        return
    for key, child in value.items():
        if isinstance(child, str):
            if key in PERSON_FIELDS or (inside and key in INNER_FIELDS):
                names |= _with_parts(child)
            continue
        if key == "members" and isinstance(child, dict):
            names.update(member for member in child if isinstance(member, str))
        _walk_loot(child, names, inside or key in PERSON_TABLES)


def _walk_tank(db, names):
    log = db.get("log") if isinstance(db, dict) else None
    for entry in (log or {}).values():
        if isinstance(entry, dict) and isinstance(entry.get("text"), str):
            names.update(COLORED.findall(entry["text"]))


# 죽음 기록의 때린 사람 가운데 사람이 이름을 짓는 것(플레이어, 사냥꾼 펫). GUID를 모르면 사람으로 본다.
PERSON_GUIDS = ("Player-", "Pet-")


def _walk_deaths(db, names):
    """DeathLogDB: 죽을 때 근처에 있던 적(이름과 성)과 죽음 기록의 때린 사람(sourceName)."""
    deaths = db.get("deaths") if isinstance(db, dict) else None
    for death in (deaths or {}).values():
        if not isinstance(death, dict):
            continue
        for enemy in (death.get("enemies") or {}).values():
            if isinstance(enemy, dict) and isinstance(enemy.get("name"), str):
                surname = enemy.get("surname")
                names |= _with_parts(enemy["name"] + (" " + surname if isinstance(surname, str) and surname else ""))
        for hit in (death.get("hits") or {}).values():
            if not (isinstance(hit, dict) and isinstance(hit.get("sourceName"), str)):
                continue
            guid = hit.get("sourceGUID")
            if isinstance(guid, str) and not guid.startswith(PERSON_GUIDS):
                continue  # 몹, 탈것, 물체(2026-12-03: 몹 이름의 "죽음의"가 걸렸다)
            names |= _with_parts(hit["sourceName"])


def collect_names(wow_root, extra_words=(), allow=()):
    names = _folder_names(wow_root)
    accounts = pathlib.Path(wow_root) / "_forever_" / "WTF" / "Account"
    for path in accounts.glob("*/SavedVariables/LootCount.lua"):
        _walk_loot(svread.load(path).get("LootCountDB"), names)
    for path in accounts.glob("*/SavedVariables/TankAlert.lua"):
        _walk_tank(svread.load(path).get("TankAlertDB"), names)
    for path in accounts.glob("*/SavedVariables/DeathLog.lua"):
        _walk_deaths(svread.load(path).get("DeathLogDB"), names)
    names.update(extra_words)
    allow = set(allow)
    cleaned = {name.strip() for name in names if isinstance(name, str)}
    return {name for name in cleaned if len(name) >= MIN_LENGTH and name not in allow}


def build_pattern(names):
    by_length = sorted(names, key=len, reverse=True)
    ascii_names = [name for name in by_length if name.isascii()]
    other = [name for name in by_length if not name.isascii()]
    parts = []
    if ascii_names:
        parts.append(r"(?<![A-Za-z0-9_])(?:" + "|".join(map(re.escape, ascii_names)) + r")(?![A-Za-z0-9_])")
    if other:
        parts.append("(?:" + "|".join(map(re.escape, other)) + ")")
    return re.compile("|".join(parts)) if parts else None


def find_in_text(text, names, pattern=None):
    pattern = pattern or build_pattern(names)
    if pattern is None:
        return []
    return [(number, match.group()) for number, line in enumerate(text.splitlines(), 1)
            for match in pattern.finditer(line)]


def _git(*args):
    return subprocess.run(["git", *args], cwd=common.REPO, capture_output=True, check=True).stdout


def repo_files(mode):
    """[(상대 경로, 글)]: --staged면 git에 올려 둔 내용, --all이면 작업 폴더의 내용. 글이 아닌 파일은 뺀다."""
    if mode == "--staged":
        paths = _git("diff", "--cached", "--name-only", "--diff-filter=ACM", "-z").decode("utf-8").split("\0")
    else:
        paths = _git("ls-files", "-z", "--cached", "--others", "--exclude-standard").decode("utf-8").split("\0")
    out = []
    for rel in filter(None, paths):
        try:
            data = _git("show", f":{rel}") if mode == "--staged" else (common.REPO / rel).read_bytes()
            out.append((rel, data.decode("utf-8")))
        except (UnicodeDecodeError, FileNotFoundError, subprocess.CalledProcessError):
            continue
    return out


def main(argv):
    common.utf8_stdio()
    mode = argv[0] if argv else "--all"
    if mode not in ("--all", "--staged"):
        print(__doc__)
        return 2
    allow = set(read_words(ALLOW_FILE)) | set(read_words(LOCAL_ALLOW))
    names = collect_names(common.wow_root(), read_words(LOCAL_WORDS), allow)
    if not names:
        print("경고: 이름 목록이 비어 있어 검사하지 못함. .local/config.json의 forever 경로와 WTF 폴더를 확인하세요.")
        return 0
    pattern = build_pattern(names)
    files = repo_files(mode)
    hits = [f"{rel}:{line}: {name}" for rel, text in files for line, name in find_in_text(text, names, pattern)]
    print(f"이름 {len(names)}개로 파일 {len(files)}개를 봄 → 걸린 곳 {len(hits)}")
    for hit in hits:
        print(f"  {hit}")
    if hits:
        print("실제 이름은 지어낸 이름으로 바꾸세요. 지어낸 이름이 우연히 걸렸으면 tools/privacy_allow.txt에,\n"
              "흔한 낱말과 겹친 진짜 이름이면 .local/privacy-allow.txt에 적습니다.")
    return 1 if hits else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
