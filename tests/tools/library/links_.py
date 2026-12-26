# Trees of files with links in them (to files, directories, nowhere, themselves, upwards) and everything that asks about them, walks through them, copies, moves and deletes them
import os, sys
NAMES = ["a", "b", "c", "d", ".h"]
def cases(R, n):
    for _ in range(n):
        dirs, files, ops, loops, leads = [""], [], [], False, []
        def new():
            for _ in range(20):
                p = R.choice(dirs); q = (p + "/" if p else "") + R.choice(NAMES)
                if q not in dirs and q not in files: return q
            return "z"
        for _ in range(R.randint(1, 4)): q = new(); dirs.append(q); ops.append(f"d {q}")
        for _ in range(R.randint(1, 4)): q = new(); files.append(q); ops.append(f"f {q}")
        made = dirs[1:] + files
        for _ in range(R.randint(0, 4)):
            q = new(); up = "../" * q.count("/"); k = R.random(); files.append(q)
            if k < .55:
                t = R.choice(made); leads.append((q, t)); loops |= q.startswith(t + "/"); t = R.choice([up + t, up + t, "@/" + t, up + "./" + t + "/../" + os.path.basename(t)])
            elif k < .75: t = R.choice(["missing", up + "missing/x", "@/none"])
            elif k < .85: t = R.choice([".", ".." if up else ".", os.path.basename(q), up + (R.choice([f for f in files]))]); loops = True
            else: t = up + R.choice(files); loops = True
            ops.append(f"l {q} {t}"); made.append(q)
        # A link that leads to a place with further links, or to a link: a copy or ** that follows them all finds more ways than any disk has room for (3 GB for five links once)
        loops |= any(b.startswith(t + "/") or b == t for _, t in leads for b in [o.split(" ")[1] for o in ops if o[0] == "l"])
        if R.random() < .2 and [f for f in ops if f[0] == "f"]: ops.append(f"h {new()} {R.choice([f for f in ops if f[0] == 'f'])[2:]}")
        everything = dirs[1:] + files
        def path():
            p = R.choice(everything + ["missing", ""])
            return p + R.choice(["", "", "", "/", "/..", "/.", "/a", "/../b", "//c", "/missing/x"]) if p else "."
        for _ in range(R.randint(2, 6)):
            k = R.choice("qqqqqrrrRsswWpgGcCCmxxXuT")
            if k in "gG": a = R.choice(["*", "*/*", "a/*", "[ab]", "b", "?/a", ".*", "*/"] + ([] if loops else ["**", "**/*", "**/a", "a/**"]))
            elif k == "s": a = f"{path()} {path()}"
            elif k in "mcC":
                # a tree is never copied into itself, also not through a link: CPython would fill the disk
                a = R.choice(everything); links = [o.split(" ")[1] for o in ops if o[0] == "l"]
                far = [d for d in dirs[1:] if not (d + "/").startswith(a + "/") and not (a + "/").startswith(d + "/")]
                a = f"{a} {R.choice(far) if far and a not in links and R.random() < .4 else path() if k == 'm' and a in files and a not in links else 'new'}"
            elif k in "X": a = R.choice(everything)
            else: a = path()
            if k in "Ww" and loops and k == "W": k = "w"
            if k in "cCm" and (loops or a.split(" ")[1].startswith(a.split(" ")[0]) or "/" not in a.split(" ")[1] and a.split(" ")[1] != "new"): continue       # into itself
            ops.append(f"{k} {a}")
        yield ";".join(ops)
def known(case, x, y):
    if ";m " in case and sys.version_info < (3, 12, 5): return "shutil.move() of a link to the directory that it is moved into: as in 3.12.10"
    if len(x) > 3000 and "**" in case: return "links that lead into each other: the last round before the system gives up"
    if os.name == "nt":
        a, b = x.split(" | "), y.split(" | ")
        if len(a) == len(b) and all(p == q or "Error" in p and "Error" in q for p, q in zip(a, b)): return "Windows: another class or number of the error, see failure() in os.c"
