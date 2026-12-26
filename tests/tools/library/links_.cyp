import glob, os, shutil, sys, tempfile
from pathlib import Path
def kind(e) -> str: return f"{type(e).__name__}({e.errno})"
def yes(b: bool) -> str: return "1" if b else "0"
def tidy(s: str, root: str) -> str: return s.replace("\\\\?\\", "").replace("\\", "/").replace(root, "@").replace(os.path.dirname(root), "^")
def name(root: str, p: str) -> str: return root + "/" + p if p != "." else root
def about(p: str) -> str:
    q = Path(p)
    return yes(os.path.islink(p)) + yes(os.path.lexists(p)) + yes(os.path.exists(p)) + yes(os.path.isdir(p)) + yes(os.path.isfile(p)) + yes(os.path.isjunction(p)) + yes(os.path.ismount(p)) + yes(q.is_symlink()) + yes(q.exists()) + yes(q.is_dir()) + yes(q.is_file())
def content(root: str) -> str:
    out: list[str] = []
    for top, dirs, files in os.walk(root):
        for n in dirs + files:
            p = os.path.join(top, n)
            s = tidy(p, root)
            if os.path.islink(p): s += "->" + tidy(os.readlink(p), root)
            elif os.path.isfile(p):
                with open(p) as f: s += "=" + f.read()
            out.append(s)
    return " ".join(sorted(out))
def walked(root: str, p: str, down: bool, follow: bool) -> str:
    out: list[str] = []
    for top, dirs, files in os.walk(p, topdown=down, followlinks=follow):
        dirs.sort()
        out.append(tidy(top, root) + str(sorted(dirs)) + str(sorted(files)))
        if len(out) > 60: break
    return " ".join(sorted(out))
def one(root: str, op: str, a: str, b: str) -> str:
    p = name(root, a)
    if op == "q": return about(p)
    if op == "r": return tidy(os.path.realpath(p), root)
    if op == "R": return tidy(os.path.realpath(p, strict=True), root) + " " + tidy(str(Path(p).resolve()), root)
    if op == "s": return yes(os.path.samefile(p, name(root, b))) + yes(Path(p).samefile(name(root, b)))
    if op == "w": return walked(root, p, True, False) + " # " + walked(root, p, False, False)
    if op == "W": return walked(root, p, True, True) + " # " + walked(root, p, False, True)
    if op == "p":
        out = [tidy(str(t), root) + str(sorted(d)) + str(sorted(f)) for t, d, f in Path(p).walk()]
        return " ".join(sorted(out))
    if op == "g": return str(sorted([tidy(x, root) for x in glob.glob(p, recursive=True)])) + str(sorted(glob.glob(a, root_dir=root, recursive=True, include_hidden=True))).replace("\\\\", "/")
    if op == "G": return str(sorted([tidy(str(x), root) for x in Path(root).glob(a)]))
    if op == "x":
        v, w = os.stat(p), os.lstat(p)
        e = sorted([f"{x.name}{yes(x.is_symlink())}{yes(x.is_dir())}{yes(x.is_file())}{yes(x.is_dir(follow_symlinks=False))}{yes(x.is_file(follow_symlinks=False))}" for x in os.scandir(p)]) if os.path.isdir(p) else []
        return f"{v.st_mode:o} {w.st_mode:o} {v.st_nlink if os.path.isfile(p) else 0} {v.st_size if os.path.isfile(p) else 0} {v.st_ino == w.st_ino} {e}"
    if op == "T": return tidy(os.readlink(p), root) + " " + tidy(str(Path(p).readlink()), root)
    if op == "u":
        os.remove(p)
        return content(root)
    if op == "X":
        shutil.rmtree(p)
        return content(root)
    if op == "m":
        shutil.move(p, name(root, b))
        return content(root)
    if op == "c":
        r = shutil.copytree(p, name(root, b))
        return tidy(r, root) + " " + content(root)
    r = shutil.copytree(p, name(root, b), symlinks=True, dirs_exist_ok=True)
    return tidy(r, root) + " " + content(root)
def case(root: str, ops: list[str]) -> str:
    out: list[str] = []
    for o in ops:
        f = o.split(" ")
        try:
            if f[0] == "d": os.mkdir(name(root, f[1]))
            elif f[0] == "f":
                with open(name(root, f[1]), "w") as g: g.write(f[1])
            elif f[0] == "l": os.symlink(f[2].replace("@", root).replace("/", os.sep), name(root, f[1]))
            elif f[0] == "h": os.link(name(root, f[2]), name(root, f[1]))
            else: out.append(one(root, f[0], f[1], f[2] if len(f) > 2 else ""))
        except shutil.Error as e: out.append("shutil.Error")
        except OSError as e: out.append(kind(e))
        except RuntimeError as e: out.append("RuntimeError")
    return " | ".join(out)
top = os.path.realpath(tempfile.mkdtemp())
n = 0
for line in open(sys.argv[1], encoding="utf-8"):
    n += 1
    root = os.path.join(top, str(n)).replace("\\", "/")
    os.mkdir(root)
    print(case(root, line.rstrip("\n").split(";")))
    shutil.rmtree(root)
shutil.rmtree(top, ignore_errors=True)       # a case may have left something above its own root
