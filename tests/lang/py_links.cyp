# Links: what they are, where they lead, and who follows them. (Windows makes them only for administrators and in the developer mode.)
import glob, os, shutil, stat, tempfile
from pathlib import Path
place = tempfile.TemporaryDirectory()
top = os.path.realpath(place.name)
os.chdir(top)
def tidy(p) -> str: return str(p).replace(top, "@").replace("\\\\?\\", "").replace("\\", "/")
def put(name: str, text: str):
    with open(name, "w", newline="") as f: f.write(text)
def main():
    os.makedirs("a/b")
    put("a/x.txt", "one")
    put("a/b/y.txt", "two")
    os.symlink("a", "to_a")
    os.symlink(os.path.join(top, "a", "x.txt"), "to_x")
    os.symlink("nowhere", "lost")
    os.symlink("me", "me")
    os.symlink(os.path.join("..", "a"), os.path.join("a", "up"))
    os.link("a/x.txt", "other_x")
    for p in ["a", "a/x.txt", "to_a", "to_x", "lost", "me", "none", "to_a/b", "other_x"]:
        q = Path(p)
        print(p, os.path.islink(p), os.path.isjunction(p), os.path.lexists(p), os.path.exists(p), os.path.isdir(p), os.path.isfile(p), q.is_symlink(), q.exists(), q.exists(follow_symlinks=False), tidy(os.path.realpath(p)))
    print(tidy(os.readlink("to_a")), tidy(os.readlink("to_x")), tidy(Path("lost").readlink()), tidy(Path("to_a/b/../x.txt").resolve()))
    for f in [lambda: os.readlink("a/x.txt"), lambda: os.readlink("none"), lambda: os.path.realpath("lost", strict=True), lambda: str(os.stat("lost").st_size), lambda: str(os.path.getsize("none"))]:
        try: print(f())
        except OSError as e: print(type(e).__name__, e.errno)
    print(os.path.samefile("a/x.txt", "to_x"), os.path.samefile("a/x.txt", "other_x"), os.path.samefile("a", "to_a"), os.path.samefile("a/x.txt", "a/b/y.txt"), os.stat("other_x").st_nlink)
    print(stat.S_ISLNK(os.lstat("to_a").st_mode), stat.S_ISDIR(os.stat("to_a").st_mode), stat.S_ISREG(os.stat("to_x").st_mode), stat.S_ISLNK(Path("lost").lstat().st_mode), stat.filemode(os.lstat("to_x").st_mode)[0])
    for follow in [False, True]:
        out: list[str] = []
        for t, ds, fs in os.walk("to_a", followlinks=follow):
            ds.sort()
            out.append(f"{tidy(t)} {ds} {sorted(fs)}")
            if len(out) == 4: break
        print(follow, out)
    print([tidy(t) for t, ds, fs in os.walk(".", topdown=False)][-1], sorted([tidy(p) for p, ds, fs in Path(".").walk()]))
    with os.scandir(".") as entries: print(sorted([f"{e.name} {e.is_symlink()} {e.is_dir(follow_symlinks=False)} {e.is_file(follow_symlinks=False)}" for e in entries]))
    print(sorted(glob.glob("*o*")), glob.glob("lost"), sorted(tidy(p) for p in Path(".").glob("**/*.txt")), sorted(tidy(p) for p in Path(".").rglob("up")))
    shutil.copytree("a", "copy", symlinks=True)
    print(sorted(os.listdir("copy")), os.path.islink("copy/up"), tidy(os.readlink("copy/up")))
    shutil.copy("to_x", "content")
    shutil.copy("to_x", "link", follow_symlinks=False)
    print(os.path.islink("content"), os.path.islink("link"), open("link").read())
    try: shutil.rmtree("to_a")
    except OSError as e: print(e)
    shutil.rmtree("copy")
    print(sorted(os.listdir("a")), open("a/x.txt").read())
    os.unlink("to_a")
    Path("lost").unlink()
    Path("lost").unlink(missing_ok=True)
    shutil.move("to_x", "a/moved")
    Path("again").symlink_to("other_x")
    Path("hard").hardlink_to("other_x")
    print(sorted(os.listdir(".")), os.path.islink("a/moved"), Path("again").read_text(), Path("hard").samefile("other_x"))
    os.replace("other_x", "again")
    print(os.path.islink("again"), Path("again").read_text())
allowed = True
try:
    os.symlink("x", "try")
    os.unlink("try")
except OSError: allowed = False
if allowed: main()
else: print("no links on this computer")
os.chdir(os.path.dirname(top))
place.cleanup()
