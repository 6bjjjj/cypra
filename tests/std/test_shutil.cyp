import shutil
from shutil import path

extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_mkdir(path: str, parents: bool)
extern def cys_listdir(path: str) -> list[str]
extern def cys_run(argv: list[str], stdin_text: str?) -> int
extern def cys_run_code(h: int) -> int

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"
def write(p: str, text: str):
    with open(p, "w") as f: f.write(text)
def read(p: str) -> str:
    with open(p) as f: return f.read()

test "copy, move, delete":
    top = path.join(cys_tempdir(), f"cypra_shutil_{cys_pid()}")
    src, dst = path.join(top, "src"), path.join(top, "dst")
    cys_mkdir(path.join(src, "sub"), True)
    write(path.join(src, "a.txt"), "A")
    write(path.join(src, "b.tmp"), "B")
    write(path.join(src, "sub", "c.txt"), "C")
    a = path.join(src, "a.txt")
    assert shutil.copy(a, path.join(src, "sub")) == path.join(src, "sub", "a.txt") and read(path.join(src, "sub", "a.txt")) == "A"
    assert fails(lambda: print(shutil.copy(a, src))).endswith("are the same file") and fails(lambda: print(shutil.copyfile(path.join(top, "no"), a))).startswith("FileNotFoundError")
    shutil.copytree(src, dst, ignore=shutil.ignore_patterns("*.tmp", "x*"))
    assert sorted(cys_listdir(dst)) == ["a.txt", "sub"] and read(path.join(dst, "sub", "c.txt")) == "C"
    assert fails(lambda: print(shutil.copytree(src, dst))).startswith("FileExistsError: [Errno 17] File exists")
    shutil.copytree(src, dst, dirs_exist_ok=True)
    assert sorted(cys_listdir(dst)) == ["a.txt", "b.tmp", "sub"]
    assert shutil.move(path.join(dst, "a.txt"), path.join(dst, "sub", "moved")) == path.join(dst, "sub", "moved") and not path.exists(path.join(dst, "a.txt"))
    assert fails(lambda: print(shutil.move(dst, path.join(dst, "sub")))).startswith("Error: Cannot move a directory")
    shutil.move(dst, path.join(top, "dst2"))                    # a name that starts with the old one
    assert path.isdir(path.join(top, "dst2", "sub")) and not path.exists(dst)
    assert shutil.move(path.join(top, "dst2"), src) == path.join(src, "dst2") and read(path.join(src, "dst2", "sub", "moved")) == "A"
    assert fails(lambda: print(shutil.move(path.join(top, "none"), src))).startswith("FileNotFoundError")
    shutil.rmtree(top)
    assert not path.exists(top) and fails(lambda: shutil.rmtree(top)).startswith("FileNotFoundError")
    shutil.rmtree(top, ignore_errors=True)

test "rmtree does not follow links":
    top = path.join(cys_tempdir(), f"cypra_link_{cys_pid()}")
    precious, tree = path.join(top, "precious"), path.join(top, "tree")
    cys_mkdir(precious, True)
    cys_mkdir(tree, True)
    write(path.join(precious, "keep.txt"), "K")
    link = path.join(tree, "link")
    h = cys_run(["cmd.exe", "/d", "/c", "mklink", "/J", link, precious] if path.sep == "\\" else ["ln", "-s", precious, link], None)
    assert cys_run_code(h) == 0 and path.exists(path.join(link, "keep.txt"))
    shutil.rmtree(tree)
    assert not path.exists(tree) and read(path.join(precious, "keep.txt")) == "K"
    shutil.rmtree(top)

test "which":
    assert shutil.which("cmd" if path.sep == "\\" else "sh") is not None and shutil.which("no-such-program-x") is None
    assert shutil.which("sh", "") is None
    assert shutil.get_terminal_size()[0] > 0
