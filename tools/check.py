"""애드온 검사: TOC, Lua 블록 짝, 모르는 전역 이름, 맨 바깥 local 수, CRLF.

사용법: python -I tools/check.py [애드온 이름 또는 그 안의 파일 경로 ...]
  이름을 주지 않으면 addons/의 모든 애드온을 본다. 실패가 하나라도 있으면 종료 코드 1.

이 PC에는 Lua 실행기가 없어서 진짜 문법 검사(luac -p)는 하지 않는다.
- 블록 짝: function/if/do/repeat과 end/until, 괄호 ( { [ 의 짝
- 모르는 이름: 키워드, local, 매개변수, for 변수, 대입한 이름, tools/wow_globals.txt,
  TOC의 SavedVariables 어디에도 없는 이름. 오타를 잡으려는 것이다. Libs 폴더(남의 라이브러리)는 보지 않는다.
- 맨 바깥 local: Lua 5.1은 한 함수에 local 200개까지다(파일 본문도 함수 하나). 190개부터 경고.
"""
import bisect
import dataclasses
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402

KEYWORDS = set("""and break do else elseif end false for function goto if in local nil not or repeat
return then true until while self""".split())
LOCAL_WARN, LOCAL_LIMIT = 190, 200
REQUIRED_META = ("Interface", "Title", "Version")
WANTED_META = ("Notes", "Notes-koKR", "Category")
GLOBALS_FILE = pathlib.Path(__file__).with_name("wow_globals.txt")

LONG_OPEN = re.compile(r"\[(=*)\[")
TOKEN = re.compile(r"[A-Za-z_]\w*|[(){}\[\]]")
OPENERS = {"function", "if", "do", "repeat"}
BRACKET_FOR = {")": "(", "}": "{", "]": "["}
IDENT = re.compile(r"(?<![\w.:])([A-Za-z_]\w*)")
LOCAL_FUNCTION = re.compile(r"\blocal\s+function\s+([A-Za-z_]\w*)")
LOCAL_NAMES = re.compile(r"\blocal\s+([A-Za-z_][\w \t,]*?)[ \t]*(?==|\n|;|$)")
FUNCTION_PARAMS = re.compile(r"\bfunction\b\s*([A-Za-z_][\w.:]*)?\s*\(([^)]*)\)")
FOR_NAMES = re.compile(r"\bfor\s+([A-Za-z_][\w \t,]*?)\s*(?:=|\bin\b)")
ASSIGNED = re.compile(r"(?<![\w.:])([A-Za-z_]\w*)\s*=(?!=)")
ASSIGNED_LIST = re.compile(r"^[ \t]*([A-Za-z_][\w \t,]*?)[ \t]*=(?!=)", re.M)
TOP_LOCAL = re.compile(r"^local\s+(?:function\s+([A-Za-z_]\w*)|([A-Za-z_][\w \t,]*?)[ \t]*(?==|$))", re.M)


@dataclasses.dataclass
class Report:
    name: str
    errors: list = dataclasses.field(default_factory=list)
    warnings: list = dataclasses.field(default_factory=list)
    lua_count: int = 0
    most_locals: tuple = (0, "")


def _long_end(text, start, level):
    end = text.find("]" + level + "]", start)
    return -1 if end < 0 else end + len(level) + 2


def strip_lua(text, problems=None):
    """주석과 문자열을 비운다. 줄 번호가 맞게 줄바꿈은 그대로 둔다.
    problems(목록)를 주면 닫히지 않은 문자열을 (줄, 내용)으로 담는다."""
    out, i, n = [], 0, len(text)

    def note(position, message):
        if problems is not None:
            problems.append((text.count("\n", 0, position) + 1, message))

    while i < n:
        char = text[i]
        if text.startswith("--", i):
            match = LONG_OPEN.match(text, i + 2)
            if match:
                end = _long_end(text, match.end(), match.group(1))
                if end < 0:
                    note(i, "긴 주석이 닫히지 않음")
                    end = n
                out.append("\n" * text.count("\n", i, end))
                i = end
            else:
                newline = text.find("\n", i)
                i = n if newline < 0 else newline
        elif char == "[" and LONG_OPEN.match(text, i):
            match = LONG_OPEN.match(text, i)
            end = _long_end(text, match.end(), match.group(1))
            if end < 0:
                note(i, "긴 문자열이 닫히지 않음")
                end = n
            out.append('""' + "\n" * text.count("\n", i, end))
            i = end
        elif char in "\"'":
            j, newlines = i + 1, 0
            while j < n and text[j] != char and text[j] != "\n":
                if text[j] == "\\" and j + 1 < n:
                    newlines += text[j + 1] == "\n"
                    j += 2
                else:
                    j += 1
            if j >= n or text[j] != char:
                note(i, "문자열이 줄 안에서 닫히지 않음")
                out.append('""' + "\n" * newlines)
                i = j
            else:
                out.append('""' + "\n" * newlines)
                i = j + 1
        else:
            out.append(char)
            i += 1
    return "".join(out)


class _Lines:
    def __init__(self, code):
        self.starts = [m.start() for m in re.finditer("\n", code)]

    def at(self, position):
        return bisect.bisect_left(self.starts, position) + 1


def block_errors(code):
    """[(줄, 내용)]: 짝이 맞지 않는 블록과 괄호."""
    lines, stack, problems = _Lines(code), [], []
    for match in TOKEN.finditer(code):
        token, line = match.group(), None
        if token in OPENERS or token in "({[":
            stack.append((token, lines.at(match.start())))
        elif token in BRACKET_FOR:
            line = lines.at(match.start())
            if not stack or stack[-1][0] != BRACKET_FOR[token]:
                top = stack[-1][0] if stack else "없음"
                problems.append((line, f"'{token}' 짝이 맞지 않음 (열려 있는 것: {top})"))
            if stack:
                stack.pop()
        elif token in ("end", "until"):
            line = lines.at(match.start())
            want = ("repeat",) if token == "until" else ("function", "if", "do")
            if not stack or stack[-1][0] not in want:
                top = stack[-1][0] if stack else "없음"
                problems.append((line, f"'{token}'에 맞는 블록이 없음 (열려 있는 것: {top})"))
            if stack:
                stack.pop()
    problems += [(line, f"'{token}'이(가) 닫히지 않음") for token, line in stack]
    return sorted(problems)


def _split(names):
    return {name.strip() for name in names.split(",") if name.strip()}


def defined_names(code):
    """이 코드에서 만들어지는 이름: local, 함수 이름과 매개변수, for 변수, 대입한 이름(표 필드 포함)."""
    names = set(LOCAL_FUNCTION.findall(code))
    for group in LOCAL_NAMES.findall(code):
        names |= _split(group)
    for function_name, params in FUNCTION_PARAMS.findall(code):
        if function_name and re.fullmatch(r"[A-Za-z_]\w*", function_name):
            names.add(function_name)
        names |= {name for name in _split(params) if name != "..."}
    for group in FOR_NAMES.findall(code):
        names |= _split(group)
    names |= set(ASSIGNED.findall(code))
    for group in ASSIGNED_LIST.findall(code):
        names |= _split(group)
    return names


def unknown_names(code, known):
    """[(줄, 이름)]: 어디서도 만들지 않았고 알려진 전역도 아닌 이름(이름마다 처음 나온 줄 하나)."""
    allowed = KEYWORDS | set(known) | defined_names(code)
    lines, seen, out = _Lines(code), set(), []
    for match in IDENT.finditer(code):
        name = match.group(1)
        if name not in allowed and name not in seen:
            seen.add(name)
            out.append((lines.at(match.start()), name))
    return out


def top_level_locals(code):
    count = 0
    for function_name, names in TOP_LOCAL.findall(code):
        count += 1 if function_name else len(_split(names))
    return count


def load_known_globals(path=GLOBALS_FILE):
    names = set()
    if pathlib.Path(path).exists():
        for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines():
            names.update(line.split("#", 1)[0].split())
    return names


def _is_lib(folder, path):
    return path.relative_to(folder).parts[0].lower() == "libs"


def _addon_globals(folder, files):
    """애드온이 스스로 만드는 전역(0열 대입, 0열 function 이름): 다른 파일에서 써도 된다."""
    names = set()
    for path in files:
        code = strip_lua(common.read_text(path))
        names |= set(re.findall(r"^([A-Za-z_]\w*)\s*=(?!=)", code, re.M))
        names |= set(re.findall(r"^function\s+([A-Za-z_]\w*)\s*\(", code, re.M))
    return names


def check_addon(folder, known=None):
    folder = pathlib.Path(folder)
    report = Report(folder.name)
    toc_file = common.toc_path(folder)
    if not toc_file.exists():
        report.errors.append(f"{toc_file.name} 없음")
        return report
    toc = common.read_toc(toc_file)
    for key in REQUIRED_META:
        if not toc["meta"].get(key):
            report.errors.append(f"{toc_file.name}: ## {key} 없음")
    for key in WANTED_META:
        if not toc["meta"].get(key):
            report.warnings.append(f"{toc_file.name}: ## {key} 없음")
    if "\r" in common.read_text(toc_file):
        report.errors.append(f"{toc_file.name}: CRLF 줄바꿈 (LF로 바꿔야 함)")
    for entry, path in common.toc_entries(folder):
        if not path.exists():
            report.errors.append(f"{toc_file.name}: 목록의 파일이 없음: {entry}")

    files = common.lua_files(folder)
    report.lua_count = len(files)
    known = (load_known_globals() if known is None else set(known)) | set(common.saved_variables(toc))
    known |= _addon_globals(folder, files)
    for path in files:
        rel = path.relative_to(folder).as_posix()
        raw = common.read_text(path)
        if "\r" in raw:
            report.errors.append(f"{rel}: CRLF 줄바꿈 (LF로 바꿔야 함)")
        problems = []
        code = strip_lua(raw, problems)
        problems += block_errors(code)
        report.errors += [f"{rel}:{line} {message}" for line, message in sorted(problems)]
        if _is_lib(folder, path):
            continue
        report.errors += [f"{rel}:{line} 모르는 이름 {name}" for line, name in unknown_names(code, known)]
        count = top_level_locals(code)
        if count > report.most_locals[0]:
            report.most_locals = (count, rel)
        if count >= LOCAL_LIMIT:
            report.errors.append(f"{rel}: 맨 바깥 local {count}개 (한도 {LOCAL_LIMIT})")
        elif count >= LOCAL_WARN:
            report.warnings.append(f"{rel}: 맨 바깥 local {count}개 (경고 {LOCAL_WARN}, 한도 {LOCAL_LIMIT})")

    loaded = set(files)
    for path in sorted(folder.rglob("*.lua")):
        if path not in loaded and not _is_lib(folder, path):
            report.warnings.append(f"{path.relative_to(folder).as_posix()}: TOC에 없는 Lua 파일")
    return report


def resolve(args):
    """이름이나 파일 경로를 애드온 이름으로 바꾼다."""
    names = common.addon_names()
    picked = []
    for arg in args:
        if arg in names:
            picked.append(arg)
            continue
        path = pathlib.Path(arg).resolve()
        try:
            name = path.relative_to(common.ADDONS.resolve()).parts[0]
        except (ValueError, IndexError):
            name = None
        if name not in names:
            raise SystemExit(f"모르는 애드온: {arg} (있는 것: {', '.join(names)})")
        picked.append(name)
    return list(dict.fromkeys(picked)) or names


def format_report(report):
    if report.errors:
        head = f"{report.name}: 실패 {len(report.errors)}, 경고 {len(report.warnings)}"
    else:
        count, rel = report.most_locals
        head = f"{report.name}: OK (Lua {report.lua_count}개, 맨 바깥 local 최대 {count}/{LOCAL_LIMIT} {rel})"
    lines = [head]
    lines += [f"  실패  {message}" for message in report.errors]
    lines += [f"  경고  {message}" for message in report.warnings]
    return "\n".join(lines)


def main(argv):
    common.utf8_stdio()
    known = load_known_globals()
    failed = False
    for name in resolve(argv):
        report = check_addon(common.ADDONS / name, known)
        print(format_report(report))
        failed |= bool(report.errors)
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
