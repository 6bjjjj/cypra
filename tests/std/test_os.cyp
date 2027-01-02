import stat, os, time
import os.path
from os import path

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

def scratch(name: str) -> str:
    d = path.join(os.environ.get("TEMP") ?? "/tmp", f"cypra_os_{os.getpid()}_{name}")
    os.makedirs(d)
    return d
def write(p: str, text: str):
    with open(p, "w") as f: f.write(text)

test "environment":
    os.environ["CYPRA_T1"] = "héllo"
    assert os.environ["CYPRA_T1"] == "héllo" and "CYPRA_T1" in os.environ
    assert os.getenv("CYPRA_T1") == "héllo" and os.getenv("CYPRA_NONE") is None and os.getenv("CYPRA_NONE", "d") == "d"
    assert os.environ.get("CYPRA_NONE") is None and os.environ.get("CYPRA_NONE", "x") + "y" == "xy"
    assert os.environ.copy()["CYPRA_T1"] == "héllo" and "CYPRA_T1" in list(os.environ) and len(os.environ) > 1
    assert os.environ.setdefault("CYPRA_T1", "z") == "héllo"
    del os.environ["CYPRA_T1"]
    assert "CYPRA_T1" not in os.environ
    assert fails(lambda: print(os.environ["CYPRA_T1"])).startswith("KeyError")
    os.putenv("CYPRA_T2", "1")
    assert os.environ.pop("CYPRA_T2") == "1" and os.getenv("CYPRA_T2") is None
    os.unsetenv("CYPRA_T2")

test "directories":
    d = scratch("dirs")
    sub = path.join(d, "a", "b")
    os.makedirs(sub)
    os.makedirs(sub, exist_ok=True)
    assert fails(lambda: os.makedirs(sub)).startswith("FileExistsError: [Errno 17] File exists")
    assert fails(lambda: os.mkdir(sub)).startswith("FileExistsError")
    assert fails(lambda: os.mkdir(path.join(d, "no", "x"))).startswith("FileNotFoundError")
    write(path.join(d, "one.txt"), "12345")
    write(path.join(sub, "two.txt"), "")
    assert sorted(os.listdir(d)) == ["a", "one.txt"]
    assert path.isdir(sub) and not path.isfile(sub) and path.isfile(path.join(d, "one.txt")) and not path.exists(path.join(d, "q"))
    st = os.stat(path.join(d, "one.txt"))
    assert st.st_size == 5 and st.st_mtime > 1.6e9 and path.getsize(path.join(d, "one.txt")) == 5 and stat.S_ISDIR(os.stat(d).st_mode)
    assert fails(lambda: print(path.getsize(path.join(d, "q")))).startswith("FileNotFoundError: [Errno 2] No such file or directory")
    seen = [(path.relpath(t, d), ds, fs) for t, ds, fs in os.walk(d)]
    assert seen == [(".", ["a"], ["one.txt"]), ("a", ["b"], []), (path.join("a", "b"), [], ["two.txt"])]
    assert [path.basename(t) for t, _, _ in os.walk(d, topdown=False)][:2] == ["b", "a"]
    pruned = 0
    for _, ds, _ in os.walk(d):
        ds.clear()
        pruned += 1
    assert pruned == 1 and len(list(os.walk(path.join(d, "none")))) == 0
    es = sorted(os.scandir(d), key=lambda e: e.name)
    assert [(e.name, e.is_dir(), e.is_file()) for e in es] == [("a", True, False), ("one.txt", False, True)] and es[1].stat().st_size == 5
    assert fails(lambda: os.rmdir(d)).startswith("OSError")
    assert fails(lambda: os.remove(d)).startswith("PermissionError: [Errno 13]" if os.name == "nt" else "IsADirectoryError: [Errno 21]")
    os.replace(path.join(d, "one.txt"), path.join(sub, "two.txt"))
    assert path.getsize(path.join(sub, "two.txt")) == 5
    os.unlink(path.join(sub, "two.txt"))
    os.removedirs(sub)
    assert not path.exists(d)

def hold(p: str, open_now: Channel[int]):
    with open(p) as f:
        open_now.send(1)
        time.sleep(0.05)

test "a file that somebody reads is replaced":
    d = scratch("replace")
    a, b = path.join(d, "a.txt"), path.join(d, "b.txt")
    with open(a, "w") as f: f.write("old")
    for i in range(300):                                    # Windows refuses while a virus scanner looks at the file that was just written
        with open(b, "w") as f: f.write(f"new {i}")
        os.replace(b, a)
        assert open(a).read() == f"new {i}" and not path.exists(b)
    with open(b, "w") as f: f.write("last")
    ready = Channel[int](1)
    t = spawn hold(a, ready)
    ready.recv()
    os.replace(b, a)
    t.join()
    assert open(a).read() == "last"
    os.mkdir(b)
    assert fails(lambda: os.replace(a, b)).startswith("PermissionError" if os.name == "nt" else "IsADirectoryError")
    os.rmdir(b)
    os.remove(a)
    os.rmdir(d)

test "current directory and process":
    d = scratch("cwd")
    old = os.getcwd()
    os.chdir(d)
    assert path.samefile(os.getcwd(), d) and path.abspath("x") == path.join(os.getcwd(), "x")
    os.chdir(old)
    os.rmdir(d)
    assert fails(lambda: os.chdir(d)).startswith("FileNotFoundError")
    assert os.getpid() > 0 and 1 <= (os.process_cpu_count() ?? 0) <= (os.cpu_count() ?? 0)
    a, b = os.urandom(40), os.urandom(40)
    assert len(a) == 40 and a != b and os.urandom(0) == []
    assert os.system("exit 3") == 3

test "path":
    assert path.join("a", "b", "c.txt") == "a" + os.sep + "b" + os.sep + "c.txt" and path.join("a", "") == "a" + os.sep
    assert os.path.basename("a/b.c") == "b.c" and path.dirname("a/b.c") == "a" and path.split("/x") == ("/", "x")
    assert path.splitext("a.b/c") == ("a.b/c", "") and path.splitext("x.tar.gz") == ("x.tar", ".gz") and path.splitext(".rc") == (".rc", "")
    assert path.normpath("a/./b/../c//d") == path.join("a", "c", "d") and path.normpath("") == "." and path.normpath("../..") == path.join("..", "..")
    assert path.relpath("a/b", "a/c/d") == path.join("..", "..", "b") and path.relpath("a", "a") == "."
    assert path.commonpath(["a/b/c", "a/b/d"]) == path.join("a", "b") and path.commonprefix(["abc", "abd"]) == "ab" and path.commonprefix([]) == ""
    assert fails(lambda: print(path.commonpath([]))).startswith("ValueError") and fails(lambda: print(path.relpath(""))).startswith("ValueError")
    os.environ["CYPRA_V"] = "v"
    assert path.expandvars("$CYPRA_V/${CYPRA_V}x/$CYPRA_NO") == "v/vx/$CYPRA_NO"
    assert path.expanduser("~/x").endswith("/x") and path.expanduser("~") != "~" and path.expanduser("a~") == "a~"
    if os.name == "nt":
        assert path.join("C:/a", "D:b") == "D:b" and path.join("C:a", "\\x") == "C:\\x" and path.splitdrive("\\\\s\\h\\f") == ("\\\\s\\h", "\\f")
        assert path.isabs("C:/x") and not path.isabs("C:x") and path.normcase("A/B") == "a\\b"
    else:
        assert path.join("/a", "/b") == "/b" and path.isabs("/x") and not path.isabs("x") and path.normcase("A/B") == "A/B"
