# A % format does the same with flags, widths and precisions whether it is written in the program or known only when it runs.
def d(f, *a):
    try: return f % a
    except (ValueError, TypeError, KeyError) as e: return type(e).__name__
w, p = 7, 2
print("[%*d] [%-*d] [%0*d] [%+*d] [%*s] [%-*s] [%*.*f] [%.*e]" % (w, 5, w, 5, w, 5, w, 5, w, "ab", w, "ab", w, p, 2.5, p, 1234.5))
w = -7
print("[%*d] [%-*d] [%0*d] [%+*d] [%*s] [%-*s] [%*.*f]" % (w, 5, w, 5, w, 5, w, 5, w, "ab", w, "ab", w, p, 2.5))
p = -3
print("[%.*f] [%.*s]" % (p, 2.7, 2, "abcdef"))
x = -42
print("%.3d|%8.3d|%-8.3d|%08.3d|%+.4d|%#.4x|%.0d|%.5o" % (x, x, x, x, 7, 255, 0, 8))
print("%.*d|%*.*d" % (4, 5, 8, 3, 5))
print("%a %r %5a|%-8a|" % ("é", "é", 1, "ü"), f"{'é'!r}", "{!a:>8}|{!a}".format("ß", [1, "ö"]))
print("100%% %s%%(x) %%(y)s %%" % 5, "%(a)s%%(b) %(a)d" % {"a": 3})
print("%c%c %3c|%-3c|" % (65, "b", "c", 100), "%.1f%%" % 99.5, "%s" % None, "%5.1s|" % "xyz", "%-5r|" % "q")
print(d("%*d", -6, 42), d("%.3d", 2.5), d("%a", "é"), d("%5%"), d("%c", "ab"), d("%d", "x"), d("%s"), d("%s %s", 1), d("%", 1), d("%z", 1), d("%*d", "x", 1))
print(d("%-+8.3f|% d|%+d|%+s|%05s", 2.5, 3, 4, "s", "t"), d("%#x %#o %X", 255, 8, 255), d("%.2s|%5.1f|%e", "abc", 2.25, 1e10), d("%i %u", 3.9, -2))
print(d("%ld %hd %Lf", 3, 4, 5.0), d("%05d|%-05d|%+05d", -3, -3, 3), d("%c|%3c|%-3c", 65, "x", 66), d("%s", (1, 2)), d("%r %s", "a", ["a"]))
class M:
    def __str__(self): return "text"
    def __repr__(self): return "repr"
    def __format__(self, s): return "format" + s
print("%s %r %a %8s|%-6s|%.2s" % (M(), M(), M(), M(), M(), M()), f"{M()} {M():x} {M()!s} {M()!s:>6}", d("%s %r", M(), M()))
def whole(f: str, x: int) -> str: return f % x
def real(f: str, x: float) -> str: return f % x
def text(f: str, x: str) -> str: return f % x
for flags in ["", "-", "+", " ", "0", "#", "-0", "+-#0"]:
    for width in ["", "6"]:
        for prec in ["", ".0", ".", ".3"]:
            head = "[%" + flags + width + prec
            print(head, [whole(head + k + "]", x) for k in "dixXosrc" for x in [0, 65, 1234]], [whole(head + k + "]", -42) for k in "dxXor"])
            print(head, [real(head + k + "]", x) for k in "feEgG" for x in [0.0, -0.0, 2.5, -1234.5678, 1e10]], [text(head + k + "]", x) for k in "sr" for x in ["", "abcdef"]])
