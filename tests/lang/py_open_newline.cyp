# Every newline= of open(), for reading, writing, lines, parts and positions
import io, os, tempfile
ENDS = [None, "", "\n", "\r", "\r\n"]
TEXTS = [b"", b"a", b"\r", b"\n", b"\r\n", b"a\rb", b"a\rb\nc\r\nd", b"a\r", b"\r\r\n\n\rx", b"\xc3\xa9\r\xe2\x82\xac\r\n\n", b"one\r\ntwo\r\n", b"x\n\ry\r"]
place = tempfile.TemporaryDirectory()
name = os.path.join(place.name, "t.txt")
def put(data):
    with open(name, "wb") as f: f.write(data)
def get():
    with open(name, "rb") as f: return f.read()
for t in TEXTS:
    put(t)
    for e in ENDS:
        with open(name, newline=e, encoding="utf-8") as f: a = f.read()
        with open(name, newline=e, encoding="utf-8") as f: b = f.readlines()
        with open(name, newline=e, encoding="utf-8") as f: c = [line for line in f]
        d = []
        with open(name, newline=e, encoding="utf-8") as f:
            while True:
                s = f.readline()
                if not s: break
                d.append(s)
        g = []
        with open(name, newline=e, encoding="utf-8") as f:
            while True:
                s = f.read(2)
                if not s: break
                g.append(s)
        with open(name, newline=e, encoding="utf-8") as f: h = [f.read(1), f.readline(), f.read(1), f.read()]
        print(repr(t), repr(e), repr(a), b, b == c, b == d, "".join(b) == a, g, h)
        with open(name, newline=e, encoding="latin-1") as f: print(f.readlines())
for e in ENDS:
    for s in ["", "\n", "a\nb\r\nc\rd", "\n\n\r"]:
        with open(name, "w", newline=e) as f: n = f.write(s)
        a = get()
        with open(name, "a", newline=e) as f:
            f.writelines(["x\n", "\n"])
            print("p", 1, file=f)
        b = get()
        with open(name, "w", newline=e, encoding="latin-1") as f: f.write(s)
        print(repr(e), repr(s), n, a if e is not None else a.replace(b"\r\n", b"\n"), b if e is not None else b.replace(b"\r\n", b"\n"), get() == a)
        with open(name, "w", newline=e) as f:
            f.write(s + "\n")
            k = f.tell()
        print(k == len(get()), len(get()) == len(s) + 1 if e != "\r\n" and (e is not None or os.linesep == "\n") else "")
put(b"\r" * 8191 + b"\n" + b"x" * 8190 + b"\r\n" + b"y" * 5 + b"\r")
for e in ENDS:
    with open(name, newline=e) as f: v = f.readlines()
    print(repr(e), len(v), [len(x) for x in v][-4:], sum(len(x) for x in v))
    with open(name, newline=e) as f: print(len(f.read(8191)), len(f.read(1)), len(f.read(8190)), len(f.read()))
put(b"one\rtwo\r\nthree")
with open(name) as f:
    print(repr(f.readline()))
    k = f.tell()            # a number that only seek() understands
    print(repr(f.readline()), f.tell(), f.seek(0), repr(f.read()))
    f.seek(k)
    print(repr(f.readline()))
    f.seek(4)
    print(repr(f.read(4)), f.tell(), repr(f.read()))
for bad in ["x", "\n\r"]:
    try: open(name, newline=bad)
    except ValueError as x: print(type(x).__name__)
place.cleanup()
