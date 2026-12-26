import gzip, io, os, sys, tempfile
def unhex(h: str) -> bytes: return b"" if h == "-" else bytes.fromhex(h)
ENDS = [None, "", "\n", "\r", "\r\n"]
def short(s: str) -> str: return s if len(s) < 200 else f"{len(s)} {s[:20]} {s[-20:]}"
def read(f, ops: str) -> str:
    out: list[str] = []
    at = 0
    for o in ops.split(","):
        if o[0] == "r": out.append(repr(f.read(int(o[1:]))))
        elif o == "l": out.append(repr(f.readline()))
        elif o == "L": out.append(repr(f.readlines()))
        elif o == "a": out.append(repr(f.read()))
        elif o == "i": out.append(repr([s for s in f]))
        elif o == "t": at = f.tell()
        elif o == "s": f.seek(at)
        elif o == "z": f.seek(0)
        else: out.append("?")
    return " ".join([short(s) for s in out])
def one(path: str, f: list[str]) -> str:
    e = ENDS[int(f[2])]
    data = unhex(f[3])
    if f[0] == "R" or f[0] == "U":
        with open(path, "wb") as b: b.write(data)
        if f[1] == "utf-8":
            with open(path, "r" if f[0] == "R" else "r+", newline=e, encoding="utf-8") as g: return read(g, f[4])
        elif f[1] == "latin-1":
            with open(path, newline=e, encoding="latin-1") as h: return read(h, f[4])
        else:
            with open(path, newline=e, encoding="cp1252") as h: return read(h, f[4])
    text = data.decode("latin-1") if f[1] != "utf-8" else data.decode("utf-8")
    more = unhex(f[5]).decode("latin-1")
    if f[0] == "S":
        t = io.StringIO(text, newline=e)
        a = read(t, f[4])
        return a + " " + str(t.write(more)) + " " + short(repr(t.getvalue()))
    if f[0] == "G":
        with gzip.open(path, "wt", newline=e, encoding="utf-8") as g: g.write(text)
        with gzip.open(path, "rb") as g: raw = g.read()
        with gzip.open(path, "rt", newline=e, encoding="utf-8") as g: return read(g, f[4]) + " " + short(repr(raw))
    if f[1] == "utf-8":
        with open(path, "w", newline=e, encoding="utf-8") as g:
            g.write(text)
            g.writelines([more, text])
            print("p", more, file=g)
    else:
        with open(path, "w", newline=e, encoding="latin-1") as h: h.writelines([text, more])
    with open(path, "a", newline=e, encoding="utf-8") as g: g.write("\n" + more)
    with open(path, "rb") as b: return short(repr(b.read()))
with tempfile.TemporaryDirectory() as d:
    p = os.path.join(d, "f")
    for line in open(sys.argv[1], encoding="utf-8"):
        try: print(one(p, line.rstrip("\n").split("\t")))
        except ValueError as e: print("ValueError", e)
