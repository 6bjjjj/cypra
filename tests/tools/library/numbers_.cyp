import sys
# the text behind Python's repr(): only what the generator writes
def plain(s: str) -> str:
    out = ""
    i = 1
    while i < len(s) - 1:
        if s[i] != "\\":
            out += s[i]
            i += 1
        elif s[i + 1] == "x":
            out += chr(int(s[i + 2:i + 4], 16))
            i += 4
        elif s[i + 1] == "u":
            out += chr(int(s[i + 2:i + 6], 16))
            i += 6
        else:
            out += "\t" if s[i + 1] == "t" else "\n" if s[i + 1] == "n" else "\r" if s[i + 1] == "r" else s[i + 1]
            i += 2
    return out
def low(s: str) -> str: return "'" + "".join([c if 32 <= ord(c) < 127 else f"<{ord(c)}>" for c in s]) + "'"
def one(f: list[str]) -> str:
    if f[0] == "I":
        a = ""
        if f[2] == "10": a = f" {int(plain(f[1]))}"
        return f"{int(plain(f[1]), int(f[2]))}{a}"
    if f[0] == "F": return repr(float(plain(f[1])))
    if f[0] == "f": return low(format(float(f[1]), plain(f[2])))
    if f[0] == "i": return low(format(int(f[1]), plain(f[2])))
    if f[0] == "s": return low(format(plain(f[1]), plain(f[2])))
    x, n = float(f[1]), int(f[2])
    return f"{round(x, n)!r} {str(x)} {x == float(repr(x))} {x:.{max(n, 0)}f} {x:.{max(n, 0)}e}"
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    try: r = one(f)
    except ValueError as e: r = f"ValueError {low(str(e))}"
    except OverflowError as e: r = f"OverflowError {e}"
    except TypeError as e: r = f"TypeError {e}"
    print(r)
