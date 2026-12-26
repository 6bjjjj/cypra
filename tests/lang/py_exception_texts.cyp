# The text of every exception that the language itself raises, as the program sees it: the same as in CPython
# (Not here, because Cypra has one type for both: reading from a bytearray says "index out of range" like bytes, and a stored range speaks like a list.)
import math

def t(name: str, f) -> None:
    try:
        f()
        print(name, "| no exception")
    except BaseException as e:
        print(name, "|", type(e).__name__, "|", str(e), "|", repr(e), "|", len(e.args), "|", f"{e}" == str(e))
def un2(v):
    a, b = v
def un2s(v):
    a, b, *c = v
def asg(l, i): l[i] = 0
def asn(x): assert x == 3
def asm(x): assert x == 3, "not three"
z = 0; f = 0.0; m = -1; h = 70
def dl(l: list[int], i: int): del l[i]
def dk(d: dict[int, int], k: int): del d[k]
t("list", lambda: [1][5+z])
t("list[-]", lambda: [1][-5])
t("store", lambda: asg([1], 5))
t("del", lambda: dl([1], 5))
t("str", lambda: "ab"[5])
t("bytes", lambda: b"ab"[5])
t("tuple", lambda: tuple([1, 2] * (z + 1))[5 + z])
t("pop", lambda: [1].pop(4))
t("pop0", lambda: [1][:z].pop())
t("pop00", lambda: [1][:z].pop(0))
t("1/0", lambda: 1 / z)
t("1//0", lambda: 1 // z)
t("1%0", lambda: 1 % z)
t("divmod", lambda: divmod(1, z))
t("1.5/0", lambda: 1.5 / z)
t("1/0.0", lambda: 1 / f)
t("1.5//0", lambda: 1.5 // z)
t("1.5%0", lambda: 1.5 % z)
t("divmodf", lambda: divmod(1.5, z))
t("pow3", lambda: pow(2, 3, z))
t("pow3neg", lambda: pow(2, -1, 4))
t("0**-1", lambda: z ** m)
t("0.0**-1", lambda: f ** m)
t("fmod", lambda: math.fmod(1.5, f))
t("index", lambda: [1, 2].index(7))
t("indexs", lambda: ["a"].index("b"))
t("tindex", lambda: (1, 2).index(7))
t("remove", lambda: [1].remove(7))
t("sindex", lambda: "abc".index("x"))
t("rindex", lambda: "abc".rindex("x"))
t("bindex", lambda: b"abc".index(b"x"))
t("few", lambda: un2([1]))
t("many", lambda: un2([1, 2, 3]))
t("fews", lambda: un2s([1]))
t("str2", lambda: un2("a"))
t("int", lambda: int("x1"))
t("int ''", lambda: int(""))
t("intb", lambda: int("z", 16))
t("float", lambda: float("x"))
t("base", lambda: int("1", 40))
t("sqrt", lambda: math.sqrt(-1))
t("log", lambda: math.log(0))
t("exp", lambda: math.exp(1000))
t("acos", lambda: math.acos(2))
t("fact", lambda: math.factorial(-1))
t("comb", lambda: math.comb(-1, 2))
t("isqrt", lambda: math.isqrt(-1))
t("log2", lambda: math.log2(0))
t("powm", lambda: math.pow(0, -1))
t("log1p", lambda: math.log1p(-1))
t("range0", lambda: range(1, 5, z))
t("next", lambda: next(iter([1][:z])))
t("min", lambda: min([1][:z]))
t("max", lambda: max([1][:z]))
t("maxk", lambda: max([1][:z], key=abs))
t("chr", lambda: chr(-1))
t("ord", lambda: ord("ab"))
t("shift", lambda: 1 << m)
t("shiftr", lambda: 1 >> m)
t("slice0", lambda: [1][::z])
t("slices", lambda: "a"[::z])
t("nan", lambda: int(math.nan))
t("inf", lambda: int(math.inf))
t("roundnan", lambda: round(math.nan))
t("roundinf", lambda: round(math.inf))
t("floorinf", lambda: math.floor(math.inf))
t("popitem", lambda: {k: k for k in [1][:z]}.popitem())
t("setpop", lambda: ({1} - {1}).pop())
t("setremove", lambda: {1}.remove(5))
t("key", lambda: {1: 2}[5])
t("keys", lambda: {"a": 2}["b"])
t("dpop", lambda: {1: 2}.pop(5))
t("deld", lambda: dk({1: 2}, 5))
t("keyt", lambda: {(1, 2): 2}[(3, 4)])
t("split", lambda: "a".split(""))
t("assert", lambda: asn(4))
t("assertm", lambda: asm(4))
t("rep", lambda: "a".center(5, "xy"))
t("bytesv", lambda: bytes([300]))
t("fromhex", lambda: bytes.fromhex("zz"))
t("fmt", lambda: f"{1:.3d}")
t("fmt2", lambda: format("a", "d"))
t("divf", lambda: f / f)
t("sumslice", lambda: [1][z:].index(9))
t("strint", lambda: int("9" * 5 + "_"))
class P:
    def __init__(self, x: int) -> None: self.x = x
    def __repr__(self) -> str: return f"P({self.x})"
    def __eq__(self, o) -> bool: return self.x == o.x
t("objects", lambda: [P(1), P(2)].index(P(3)))
print([P(1), P(2)].index(P(2)), [1, 2, 3, 2].index(2, 2))
t("pairs", lambda: [(1, "a")].index((1, "b")))
print(pow(3, -1, 7), pow(3, -5, 7), pow(-3, -5, 7), pow(3, -5, -7), pow(2, 10, 1000), pow(5, 0, 1))
def after(xs: list[int], k: int) -> str:
    try: xs[k] = xs[k] + 1
    except IndexError as e: return "read: " + str(e)
    return "fine"
print(after([1], 3), after([1], 0))
def through() -> None:
    try: [][0]
    except IndexError as e: raise ValueError(f"wrapped: {e}")
t("wrapped", through)
