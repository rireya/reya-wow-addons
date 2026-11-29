"""WoW SavedVariables 파일을 파이썬 값으로 읽는다. 읽기만 한다(저장 파일은 절대 고치지 않는다).

사용법: python -I tools/svread.py <SavedVariables 파일> [키.키...]
  예: python -I tools/svread.py ".../SavedVariables/TankAlert.lua" TankAlertDB.reads
코드에서: from svread import load; load(path) -> {"전역 이름": 값}
"""
import json
import pathlib
import re
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402

TOKEN = re.compile(
    r'\s*(?:--[^\n]*\n\s*)*'
    r'("(?:[^"\\]|\\.)*"|[{}\[\]=,]|-?\d+\.?\d*(?:[eE][-+]?\d+)?|[A-Za-z_][A-Za-z0-9_]*)',
    re.S)


def tokenize(text):
    position, tokens = 0, []
    while True:
        match = TOKEN.match(text, position)
        if not match:
            break
        tokens.append(match.group(1))
        position = match.end()
    return tokens


def unquote(token):
    return re.sub(r'\\(.)', lambda m: {'n': '\n', 't': '\t'}.get(m.group(1), m.group(1)), token[1:-1], flags=re.S)


class Reader:
    def __init__(self, tokens):
        self.tokens = tokens
        self.index = 0

    def peek(self):
        return self.tokens[self.index]

    def take(self):
        token = self.tokens[self.index]
        self.index += 1
        return token

    def value(self):
        token = self.take()
        if token == "{":
            return self.table()
        if token.startswith('"'):
            return unquote(token)
        if token in ("true", "false"):
            return token == "true"
        if token == "nil":
            return None
        try:
            return float(token) if re.search(r'[.eE]', token) else int(token)
        except ValueError:
            return token

    def table(self):
        result, position = {}, 1
        while self.peek() != "}":
            if self.peek() == ",":
                self.take()
            elif self.peek() == "[":
                self.take()
                key = self.value()
                self.take()
                self.take()
                result[key] = self.value()
            else:
                result[position] = self.value()
                position += 1
        self.take()
        return result


def load(path):
    reader = Reader(tokenize(open(path, encoding="utf-8", errors="replace").read()))
    result = {}
    while reader.index < len(reader.tokens):
        name = reader.take()
        reader.take()
        result[name] = reader.value()
    return result


def dig(data, dotted):
    for key in dotted.split(".") if dotted else []:
        if not isinstance(data, dict):
            return None
        data = data.get(int(key)) if key.isdigit() and int(key) in data else data.get(key)
    return data


def main(argv):
    common.utf8_stdio()
    if not argv:
        print(__doc__)
        return 2
    value = dig(load(argv[0]), argv[1] if len(argv) > 1 else "")
    print(json.dumps(value, ensure_ascii=False, indent=2, default=str))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
