# Questions about files at the edges: times before 1677 and after 2262, files that may be seen but not opened, names that no file can have, long names, the iterator of
# scandir(), junctions in pathlib, numbers of errors
import os, subprocess, sys, tempfile
from pathlib import Path
windows = sys.platform == "win32"
place = tempfile.TemporaryDirectory()
os.chdir(place.name)
def put(name: str):
    with open(name, "w") as f: f.write("text")
def bad(f):
    try: return str(f())
    except OSError as e: return f"{type(e).__name__} {e.errno}"
# times
put("t")
for s in [-11644473000, -9300000000, -1, 0, 1577836800, 9300000000, 10413792000]:
    os.utime("t", (s, s))
    v = os.stat("t")
    print(os.path.getmtime("t") == float(s), v.st_mtime == s, v[8] == s, os.path.getatime("t") == s)
for n in [150, -1, -150, -1000000050, 1577836800123456789]:
    os.utime("t", ns=(n, n))
    print(os.stat("t").st_mtime_ns, os.stat("t")[8], os.path.getmtime("t"))
for x in [-0.25, 1.75, -1.5]:
    os.utime("t", (x, x))
    print(os.stat("t").st_mtime_ns, os.path.getmtime("t"))
# seen, but not opened
put("closed.txt")
os.mkdir("shut")
if windows:
    for n in ["closed.txt", "shut"]: subprocess.run(["icacls", n, "/deny", "*S-1-1-0:(S)"], capture_output=True)
else:
    os.chmod("closed.txt", 0)
    os.chmod("shut", 0)
print(os.path.lexists("closed.txt"), os.path.getmtime("closed.txt") > 1.6e9, os.path.getsize("closed.txt"), os.stat("shut").st_mtime > 1.6e9)
print(sorted([(e.name, e.is_dir(), e.is_file(), e.is_symlink()) for e in os.scandir(".")]))
if windows:
    for n in ["closed.txt", "shut"]: subprocess.run(["icacls", n, "/remove:d", "*S-1-1-0"], capture_output=True)
else: os.chmod("shut", 0o700)
# names that cannot be one
for f in [os.path.islink, os.path.isjunction, os.path.exists, os.path.lexists, os.path.isfile, os.path.isdir]: print(f("a\0b"), end=" ")
print()
for n in ["a" * 6000, "\u0e01" * 2000, "x" + "\u0e01" * 2000, "xy" + "\u00a9" * 3000]:
    for f in [lambda: open(n).read(), lambda: str(os.listdir(n)), lambda: str(os.rename(n, "y"))]:
        try: print(f())
        except OSError as e: print("OSError", n[:50] in str(e), end=" ")
print()
# scandir: every entry once
os.mkdir("three")
for n in "abc": put("three/" + n)
it = os.scandir("three")
got = []
for e in it:
    got.append(e.name)
    break
got += [e.name for e in it]
print(sorted(got), [e.name for e in it], next(it, None) is None)
with os.scandir("three") as entries: first = next(entries).name
print(first in got, [e.name for e in entries])
# a junction is a directory for pathlib, a symbolic link is not
os.makedirs("real/sub")
put("real/sub/y.txt")
os.mkdir("tree")
if windows: subprocess.run("mklink /J tree\\in real", shell=True, capture_output=True)
else: os.rename("real", "tree/in")
print(sorted(p.as_posix() for p in Path("tree").glob("**/*.txt")), sorted(p.as_posix() for p in Path("tree").rglob("*")))
print([(p.as_posix(), d, f) for p, d, f in Path("tree").walk()])
print(bad(lambda: open("three").read()) in ["PermissionError 13", "IsADirectoryError 21"], bad(lambda: open("none").read()))
os.chdir("..")
place.cleanup()
