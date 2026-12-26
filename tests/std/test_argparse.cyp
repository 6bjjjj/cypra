import argparse
from argparse import ArgumentParser, ArgumentError

def error_of(p: ArgumentParser, args: list[str]) -> str:
    try: p.parse(args)
    except ArgumentError as e: return e.message
    return " ".join(["extras:"] + p.extras) if p.extras else "ok"

test "values and types":
    p = ArgumentParser("prog", "What it does.")
    name = p.add_argument("name", help="a name")
    files = p.add_list("files")
    count = p.add_argument("--count", "-c", type=int, default=1, help="how often")
    rate = p.add_argument("--rate", type=float)
    level = p.add_argument("--level", choices=["low", "high"], default="low")
    loud = p.add_flag("--loud", "-l")
    v = p.add_count("--verbose", "-v")
    ids = p.add_list("--ids", type=int)
    p.parse(["-c", "3", "bob", "--rate=2.5", "-lvv", "a.txt", "--ids", "1", "-2", "--level", "high", "b.txt", "-v"])
    assert name.value == "bob" and files.value == ["a.txt", "b.txt"] and count.value + 1 == 4 and rate.value * 2 == 5.0
    assert level.value == "high" and loud.value and v.value == 3 and ids.value == [1, -2] and count.present

test "defaults and forms":
    def make() -> (ArgumentParser, argparse.Argument[int], argparse.Argument[str], argparse.Argument[str]):
        p = ArgumentParser("prog")
        return (p, p.add_argument("--num", "-n", type=int, default=7), p.add_argument("--opt"), p.add_argument("pos", default="dflt"))
    p, n, o, s = make()
    p.parse([])
    assert n.value == 7 and not n.present and o.get() is None and s.value == "dflt"
    try:
        print(o.value)
        assert False
    except ArgumentError: pass
    for args, want in [(["-n5"], 5), (["-n=5"], 5), (["--num", "5"], 5), (["--num=-5"], -5), (["--num", "-5"], -5), (["--nu", "6"], 6), (["-n", "1", "-n", "2"], 2)]:
        q, m, _, _ = make()
        q.parse(args)
        assert m.value == want, str(args)
    q, _, _, t = make()
    q.parse(["--", "--num"])
    assert t.value == "--num"

test "errors":
    def make() -> ArgumentParser:
        p = ArgumentParser("prog")
        p.add_argument("--num", "-n", type=int)
        p.add_argument("--need", required=True)
        p.add_argument("--number")
        p.add_flag("-q")
        p.add_argument("size", choices=["S", "L"])
        return p
    assert error_of(make(), ["--need", "1", "S"]) == "ok"
    assert error_of(make(), []) == "the following arguments are required: --need, size"
    assert error_of(make(), ["-n", "x"]) == "argument --num/-n: invalid int value: 'x'"
    assert error_of(make(), ["-n"]) == "argument --num/-n: expected one argument" and error_of(make(), ["-n", "--need", "1"]).endswith("expected one argument")
    assert error_of(make(), ["--nu", "1"]) == "ambiguous option: --nu could match --num, --number"
    assert error_of(make(), ["--need", "1", "M"]) == "argument size: invalid choice: 'M' (choose from S, L)"
    assert error_of(make(), ["--need", "1", "S", "x", "--zzz", "-k"]) == "extras: x --zzz -k"
    assert error_of(make(), ["--need", "1", "S", "-q=1"]) == "argument -q: ignored explicit argument '1'"

test "lists":
    def split(args: list[str]) -> str:
        p = ArgumentParser("prog")
        a, b, c = p.add_argument("a"), p.add_list("b", required=True), p.add_argument("c")
        try: p.parse(args)
        except ArgumentError as e: return e.message
        return f"{a.value} {b.value} {c.value}"
    assert split(["1", "2", "3", "4"]) == "1 ['2', '3'] 4" and split(["1", "2", "3"]) == "1 ['2'] 3" and split(["1", "2"]) == "the following arguments are required: c"

test "subcommands":
    p = ArgumentParser("git")
    q = p.add_flag("--quiet")
    commit = p.add_parser("commit", help="record changes")
    msg = commit.add_argument("--message", "-m", default="none")
    push = p.add_parser("push", help="send changes")
    remote = push.add_argument("remote")
    p.parse(["--quiet", "commit", "-m", "hi"])
    assert p.command == "commit" and msg.value == "hi" and q.value and not remote.present
    assert error_of(p, ["pull"]) == "argument command: invalid choice: 'pull' (choose from commit, push)" and error_of(p, []) == "the following arguments are required: command"
    assert error_of(p, ["push"]) == "the following arguments are required: remote"
    assert "positional arguments:\n  {commit,push}\n    commit       record changes\n" in p.format_help() and p.format_usage() == "usage: git [-h] [--quiet] {commit,push} ...\n"

test "help":
    p = ArgumentParser("prog", "Does something useful.", "The end.", version="prog 1.0")
    p.add_argument("input", help="input file")
    p.add_list("rest", help="more")
    p.add_argument("--count", "-c", type=int, default=1, help="how often")
    p.add_argument("--a-very-long-option-name", help="text " * 20)
    p.add_flag("--quiet", "-q")
    want = """usage: prog [-h] [--version] [--count COUNT]
            [--a-very-long-option-name A_VERY_LONG_OPTION_NAME] [--quiet]
            input [rest ...]

Does something useful.

positional arguments:
  input                 input file
  rest                  more

options:
  -h, --help            show this help message and exit
  --version             show program's version number and exit
  --count COUNT, -c COUNT
                        how often
  --a-very-long-option-name A_VERY_LONG_OPTION_NAME
                        text text text text text text text text text text text
                        text text text text text text text text text
  --quiet, -q

The end.
"""
    assert p.format_help() == want, p.format_help()
    try: p.parse(["--help"])
    except ArgumentError: assert False
