# ascii() and casefold(), and all other mappings and questions of characters: checksums over Unicode up to U+1FFFF and U+E0000 to U+E3FFF.
from dataclasses import dataclass, field
words = ["straße", "STRASSE", "Σίσυφος", "ΣΊΣΥΦΟΣ", "ﬁnd", "ı I i", "ẞ", "ŉ", "Ǆ", "plain", "MiXed 12", "", "Ꭰꭰ", "ſ", "é\n\t'\"", "😀\x7f\x80"]
for w in words: print(ascii(w), w.casefold(), ascii(w.casefold()), w.casefold() == w.lower())
print("Maße".casefold() == "MASSE".casefold(), ascii(["é", "ß"]), ascii((1, "é", ("ß", 2.5))), ascii({"ü": "ö"}), ascii(5))
def check(name: str, f):
    h, part, out = 7, 0, ""
    for n in [*range(0, 0x20000), *range(0xE0000, 0xE4000)]:
        if n < 0xD800 or n > 0xDFFF:
            c = f(chr(n))
            for x in c: h = (h * 31 + ord(x)) % 1000000007
        if n % 0x4000 == 0x3FFF:
            if part < 12 or n == 0xE3FFF: out += f" {h}"
            part += 1
    print(name + out)
check("casefold", lambda c: c.casefold())
check("lower", lambda c: c.lower())
check("upper", lambda c: c.upper())
check("title", lambda c: c.title())
check("swapcase", lambda c: c.swapcase())
print("ΑΣ ΣΑ Σ ΑΣ.".swapcase(), "ǅ".swapcase(), "ab1".isidentifier(), "1ab".isidentifier(), "Ab Cd".istitle(), "١٢".isdecimal(), "½".isnumeric())
check("capitalize", lambda c: c.capitalize())
check("alpha", lambda c: str(c.isalpha()))
check("digit", lambda c: str(c.isdigit()))
check("alnum", lambda c: str(c.isalnum()))
check("space", lambda c: str(c.isspace()))
check("up", lambda c: str(c.isupper()))
check("low", lambda c: str(c.islower()))
check("decimal", lambda c: str(c.isdecimal()))
check("numeric", lambda c: str(c.isnumeric()))
check("printable", lambda c: str(c.isprintable()))
check("istitle", lambda c: str(c.istitle()))
check("identifier", lambda c: str(c.isidentifier()) + str(("a" + c).isidentifier()))
check("repr", lambda c: repr(c))
check("strip", lambda c: c.strip())
check("lines", lambda c: str(len(("a" + c + "b").splitlines())))
check("words", lambda c: str(len(("a" + c + "b").split())))
check("ascii", lambda c: ascii(c))
# a frozen class may have fields without a hash as long as nobody asks for it
@dataclass(frozen=True)
class Row:
    name: str
    cells: list[int] = field(default_factory=list)
@dataclass(frozen=True)
class Key:
    name: str
    note: list[int] = field(default_factory=list, compare=False)
print(Row("a", [1]), Row("a") == Row("a"), len({Key("a", [1]), Key("a"), Key("b")}))
try: print(hash(Row("a")) == 0)
except TypeError as e: print(type(e).__name__, e)
