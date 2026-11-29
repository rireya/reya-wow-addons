"""TTF 글자 폭으로 글줄 너비(픽셀)를 어림한다. 커닝은 무시한다.

사용법: python -I tools/textwidth.py <ko|en> <글꼴 크기> "글" [--room 칸 폭]
  ko는 2002.ttf(한국어 클라이언트 글꼴), en은 FRIZQT__.ttf. 경로는 .local/config.json의
  font_ko, font_en이 있으면 그것, 없으면 게임 폴더에서 찾는다.
  게임은 이 값보다 몇 % 넓게 그린다(UI 배율의 글자별 반올림으로 보인다). 그래서 칸 폭의 90% 아래면 안전으로 본다.
  색 코드(|cffxxxxxx, |r)는 폭에서 뺀다.
코드에서: from textwidth import Font; Font(path).width(text, size)
"""
import pathlib
import re
import struct
import sys

sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent))  # python -I는 스크립트 폴더를 넣지 않는다
import common  # noqa: E402

SAFE_RATIO = 0.9


class Font:
    def __init__(self, path):
        data = open(path, "rb").read()
        self.data = data
        num_tables = struct.unpack(">H", data[4:6])[0]
        tables = {}
        for index in range(num_tables):
            tag, _, offset, length = struct.unpack(">4sIII", data[12 + 16 * index:28 + 16 * index])
            tables[tag.decode("latin-1")] = (offset, length)
        self.units = struct.unpack(">H", data[tables["head"][0] + 18:tables["head"][0] + 20])[0]
        hhea = tables["hhea"][0]
        metrics = struct.unpack(">H", data[hhea + 34:hhea + 36])[0]
        hmtx = tables["hmtx"][0]
        self.advances = [struct.unpack(">H", data[hmtx + 4 * i:hmtx + 4 * i + 2])[0] for i in range(metrics)]
        self.cmap = self._cmap(tables["cmap"][0])

    def _cmap(self, base):
        data = self.data
        count = struct.unpack(">H", data[base + 2:base + 4])[0]
        best = None
        for index in range(count):
            platform, encoding, offset = struct.unpack(">HHI", data[base + 4 + 8 * index:base + 12 + 8 * index])
            fmt = struct.unpack(">H", data[base + offset:base + offset + 2])[0]
            if platform == 3 and fmt in (4, 12):
                if best is None or fmt == 12:
                    best = (fmt, base + offset)
        mapping = {}
        fmt, sub = best
        if fmt == 4:
            seg2 = struct.unpack(">H", data[sub + 6:sub + 8])[0]
            ends = sub + 14
            starts = ends + seg2 + 2
            deltas = starts + seg2
            ranges = deltas + seg2
            for s in range(seg2 // 2):
                end = struct.unpack(">H", data[ends + 2 * s:ends + 2 * s + 2])[0]
                start = struct.unpack(">H", data[starts + 2 * s:starts + 2 * s + 2])[0]
                delta = struct.unpack(">h", data[deltas + 2 * s:deltas + 2 * s + 2])[0]
                range_offset = struct.unpack(">H", data[ranges + 2 * s:ranges + 2 * s + 2])[0]
                for code in range(start, end + 1):
                    if code == 0xFFFF:
                        continue
                    if range_offset == 0:
                        glyph = (code + delta) & 0xFFFF
                    else:
                        where = ranges + 2 * s + range_offset + 2 * (code - start)
                        glyph = struct.unpack(">H", data[where:where + 2])[0]
                        if glyph:
                            glyph = (glyph + delta) & 0xFFFF
                    mapping[code] = glyph
        else:
            groups = struct.unpack(">I", data[sub + 12:sub + 16])[0]
            for g in range(groups):
                start, end, first = struct.unpack(">III", data[sub + 16 + 12 * g:sub + 28 + 12 * g])
                for code in range(start, end + 1):
                    mapping[code] = first + code - start
        return mapping

    def advance(self, char):
        glyph = self.cmap.get(ord(char), 0)
        return self.advances[min(glyph, len(self.advances) - 1)]

    def width(self, text, size):
        text = re.sub(r"\|c[0-9a-fA-F]{8}", "", text).replace("|r", "")
        return sum(self.advance(char) for char in text) * size / self.units

    def missing(self, text):
        return sorted({char for char in text if ord(char) not in self.cmap and char not in "\n"})


def font_path(lang, config=None):
    config = config or common.load_config()
    if config.get(f"font_{lang}"):
        return pathlib.Path(config[f"font_{lang}"])
    forever = common.forever_path(config)
    if lang == "ko":
        return forever / "Fonts" / "2002.ttf"
    for path in (common.wow_root(config) / "_beta_" / "Fonts" / "FRIZQT__.ttf", forever / "Fonts" / "FRIZQT__.ttf"):
        if path.exists():
            return path
    return forever / "Fonts" / "FRIZQT__.ttf"


def main(argv):
    common.utf8_stdio()
    room = None
    if "--room" in argv:
        at = argv.index("--room")
        room = float(argv[at + 1])
        argv = argv[:at] + argv[at + 2:]
    if len(argv) != 3 or argv[0] not in ("ko", "en"):
        print(__doc__)
        return 2
    lang, size, text = argv[0], float(argv[1]), argv[2]
    path = font_path(lang)
    if not path.exists():
        print(f"글꼴이 없음: {path} (.local/config.json에 font_{lang}로 경로를 적어 주세요)")
        return 2
    font = Font(path)
    width = font.width(text, size)
    line = f"{lang} {size:g}px: {width:.0f}px"
    if room:
        ratio = width / room
        line += f" / 칸 {room:g}px ({ratio:.0%}) → {'안전' if ratio <= SAFE_RATIO else '빠듯 (90% 넘음)'}"
    missing = font.missing(text)
    if missing:
        line += f"\n  글꼴에 없는 글자: {''.join(missing)}"
    print(line)
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
