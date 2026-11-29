"""도구들이 함께 쓰는 것: 저장소 경로, 이 PC 설정(.local/config.json), TOC 읽기."""
import json
import pathlib
import re
import sys

REPO = pathlib.Path(__file__).resolve().parent.parent
ADDONS = REPO / "addons"
LOCAL = REPO / ".local"
CONFIG_PATH = LOCAL / "config.json"
# 노트북처럼 게임 경로가 다른 컴퓨터는 .local/config.json에 자기 경로를 적는다.
DEFAULT_CONFIG = {"forever": "R:/Blizzard/World of Warcraft/_forever_"}

XML_FILE = re.compile(r'<(?:Script|Include)\s+file\s*=\s*"([^"]+)"', re.I)


def utf8_stdio():
    """파이프로 나갈 때(Claude, git 훅) 한글이 깨지지 않게 한다."""
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")


def load_config(path=CONFIG_PATH):
    config = dict(DEFAULT_CONFIG)
    path = pathlib.Path(path)
    if path.exists():
        config.update(json.loads(path.read_text(encoding="utf-8")))
    return config


def save_config(config, path=CONFIG_PATH):
    path = pathlib.Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(json.dumps(config, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def forever_path(config=None):
    return pathlib.Path((config or load_config())["forever"])


def wow_root(config=None):
    """_forever_, _retail_, _beta_가 들어 있는 World of Warcraft 폴더."""
    return forever_path(config).parent


def addon_names(root=ADDONS):
    root = pathlib.Path(root)
    if not root.exists():
        return []
    return sorted(folder.name for folder in root.iterdir()
                  if folder.is_dir() and (folder / f"{folder.name}.toc").exists())


def toc_path(folder):
    folder = pathlib.Path(folder)
    return folder / f"{folder.name}.toc"


def read_text(path):
    """줄바꿈을 바꾸지 않고 읽는다(CRLF 검사가 보게)."""
    with open(path, encoding="utf-8", newline="") as handle:
        return handle.read()


def read_toc(path):
    meta, files = {}, []
    for raw in read_text(path).splitlines():
        line = raw.strip()
        if line.startswith("##"):
            key, sep, value = line[2:].partition(":")
            if sep:
                meta[key.strip()] = value.strip()
        elif line and not line.startswith("#"):
            files.append(line)
    return {"meta": meta, "files": files}


def saved_variables(toc):
    names = []
    for key in ("SavedVariables", "SavedVariablesPerCharacter"):
        names += [name.strip() for name in toc["meta"].get(key, "").split(",") if name.strip()]
    return names


def _path(base, entry):
    return pathlib.Path(base) / entry.replace("\\", "/")


def toc_entries(folder):
    """TOC 목록 그대로: (적힌 글, 실제 경로)."""
    folder = pathlib.Path(folder)
    return [(entry, _path(folder, entry)) for entry in read_toc(toc_path(folder))["files"]]


def _expand(path, out, seen):
    if path in seen or not path.exists():
        return
    seen.add(path)
    if path.suffix.lower() == ".xml":
        for entry in XML_FILE.findall(read_text(path)):
            _expand(_path(path.parent, entry), out, seen)
    elif path.suffix.lower() == ".lua":
        out.append(path)


def lua_files(folder):
    """게임이 읽는 순서대로 Lua 파일(XML 안의 Script, Include도 따라간다). 없는 파일은 뺀다."""
    out, seen = [], set()
    for _, path in toc_entries(folder):
        _expand(path, out, seen)
    return out
