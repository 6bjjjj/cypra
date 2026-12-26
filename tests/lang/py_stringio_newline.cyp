# io.StringIO(text, newline=...): what ends a line, and what becomes of line ends that are written
import csv, io
texts = ["", "a", "a\nb", "a\r\nb\r\n", "a\rb\r", "\r\n\r\r\n\n\r", "one\rtwo\nthree\r\nfour", "\n", "\r"]
def all_of(s: str, newline: str | None) -> str:
    f = io.StringIO(s, newline)
    lines = [x for x in f]
    f.seek(0)
    first = f.readline(2)
    second = f.readline()
    g = io.StringIO(newline=newline)
    n = g.write(s) + g.write("x\n\ry")
    g.write("\r")
    g.write("\nz")
    g.seek(1)
    rest = g.readlines()
    return f"{f.getvalue()!r} {lines} {first!r} {second!r} {n} {g.getvalue()!r} {rest} {g.tell()}"
for s in texts:
    print(all_of(s, "\n"))
    print(all_of(s, ""))
    print(all_of(s, None))
    print(all_of(s, "\r"))
    print(all_of(s, "\r\n"))
f = io.StringIO("a\nb", newline="\r\n")
f.seek(0, 2)
f.write("\nc")
f.seek(1)
f.write("\n")
print(repr(f.getvalue()), f.tell())
try: io.StringIO("", newline="x")
except ValueError as e: print(e)
print(list(csv.reader(io.StringIO("a,b\rc,\"d\re\"\r\nf\n\rg", newline=""))))
