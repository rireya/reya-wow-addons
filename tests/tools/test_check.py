"""tools/check.py 시험: 블록 짝, 모르는 이름, 맨 바깥 local 수, CRLF, TOC."""
import pathlib
import sys
import tempfile

REPO = pathlib.Path(__file__).resolve().parents[2]
sys.path.insert(0, str(REPO / "tools"))
import check  # noqa: E402
import testkit  # noqa: E402

GOOD_TOC = ("## Interface: 16001\n## Title: Demo\n## Version: 1.0.0\n## Notes: Demo\n## Notes-koKR: 데모\n"
            "## Category: Combat\n## SavedVariables: DemoDB\n\n")


def make_addon(root, files, toc=GOOD_TOC, entries=("Demo.lua",)):
    folder = pathlib.Path(root) / "Demo"
    folder.mkdir(parents=True)
    with open(folder / "Demo.toc", "w", encoding="utf-8", newline="") as handle:
        handle.write(toc + "\n".join(entries) + "\n")
    for rel, text in files.items():
        path = folder / rel.replace("\\", "/")
        path.parent.mkdir(parents=True, exist_ok=True)
        with open(path, "w", encoding="utf-8", newline="") as handle:
            handle.write(text)
    return folder


def run(files, known=("print", "ipairs", "pairs", "UnitName"), **kwargs):
    with tempfile.TemporaryDirectory() as tmp:
        return check.check_addon(make_addon(tmp, files, **kwargs), set(known))


def test_extra_end_reports_its_line():
    problems = check.block_errors(check.strip_lua("local a = 1\nif a then\nend\nend\n"))
    assert [line for line, _ in problems] == [4], problems


def test_unclosed_function_reports_open_line():
    problems = check.block_errors(check.strip_lua("local function f()\n  if x then\n  end\n"))
    assert [line for line, _ in problems] == [1], problems


def test_strings_and_comments_do_not_count():
    code = check.strip_lua('local s = "end"\n--[[ end\nend ]]\nlocal t = [==[ end\n end ]==]\n-- end\nlocal u = \'end\'\n')
    assert check.block_errors(code) == [], check.block_errors(code)
    assert code.count("\n") == 7, repr(code)


def test_unknown_global_found_with_line():
    names = check.unknown_names(check.strip_lua('local x = 1\nlocal y = UnitNmae("player")\n'), {"UnitName"})
    assert names == [(2, "UnitNmae")], names


def test_dotted_and_method_function_params_are_known():
    code = check.strip_lua("local view, obj = {}, {}\nfunction view.X(a, b)\n  return a + b\nend\n"
                           "function obj:Go(n)\n  return self.n + n\nend\n")
    assert check.unknown_names(code, set()) == [], check.unknown_names(code, set())


def test_for_variables_and_table_fields_are_known():
    code = check.strip_lua("local t = { alpha = 1, beta = 2 }\nfor index, value in ipairs(t) do\n"
                           "  print(index, value, t.alpha)\nend\nfor i = 1, 3 do print(i) end\n")
    assert check.unknown_names(code, {"ipairs", "print"}) == [], check.unknown_names(code, {"ipairs", "print"})


def test_assigned_globals_are_known():
    code = check.strip_lua('SLASH_DEMO1 = "/demo"\nSlashCmdList.DEMO = function(msg) print(SLASH_DEMO1, msg) end\n')
    assert check.unknown_names(code, {"SlashCmdList", "print"}) == []


def test_good_addon_passes():
    report = run({"Demo.lua": 'local name = UnitName("player")\nDemoDB = DemoDB or {}\nprint(name)\n'})
    assert report.errors == [], report.errors
    assert report.warnings == [], report.warnings


def test_unknown_name_fails_addon():
    report = run({"Demo.lua": 'print(UnitNmae("player"))\n'})
    assert any("UnitNmae" in error for error in report.errors), report.errors


def test_libs_skip_name_check_but_not_blocks():
    report = run({"Demo.lua": "print(1)\n", "Libs\\Lib.lua": "LibThing = SomethingUnknown\n"},
                 entries=("Libs\\Lib.lua", "Demo.lua"))
    assert report.errors == [], report.errors
    broken = run({"Demo.lua": "print(1)\n", "Libs\\Lib.lua": "local function f()\n"},
                 entries=("Libs\\Lib.lua", "Demo.lua"))
    assert any("Lib.lua" in error for error in broken.errors), broken.errors


def test_top_level_local_limits():
    warn = run({"Demo.lua": "".join(f"local v{i} = {i}\n" for i in range(195))})
    assert warn.errors == [] and any("195" in w for w in warn.warnings), (warn.errors, warn.warnings)
    fail = run({"Demo.lua": "".join(f"local v{i} = {i}\n" for i in range(200))})
    assert any("200" in error for error in fail.errors), fail.errors


def test_crlf_fails():
    report = run({"Demo.lua": "print(1)\r\nprint(2)\r\n"})
    assert any("CRLF" in error for error in report.errors), report.errors


def test_toc_meta_and_missing_file():
    no_version = run({"Demo.lua": "print(1)\n"}, toc=GOOD_TOC.replace("## Version: 1.0.0\n", ""))
    assert any("Version" in error for error in no_version.errors), no_version.errors
    no_notes = run({"Demo.lua": "print(1)\n"}, toc=GOOD_TOC.replace("## Notes-koKR: 데모\n", ""))
    assert no_notes.errors == [] and any("Notes-koKR" in w for w in no_notes.warnings), no_notes.warnings
    missing = run({"Demo.lua": "print(1)\n"}, entries=("Demo.lua", "Gone.lua"))
    assert any("Gone.lua" in error for error in missing.errors), missing.errors


def test_orphan_lua_warns():
    report = run({"Demo.lua": "print(1)\n", "Old.lua": "print(2)\n"})
    assert report.errors == [] and any("Old.lua" in w for w in report.warnings), report.warnings


if __name__ == "__main__":
    testkit.main(globals())
