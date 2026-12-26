# Sets, lists and tuples of texts that never change: a table made while compiling answers `in`
OPS = {"==", "!=", "<=", ">=", "&&", "||", "->", "+=", "-=", "*=", "/=", "::", "+", "-", "*", "/", "%", "<", ">", "=", "!", "&", "|", "^", "~", "(", ")", "{", "}", "[", "]", ",", ";", ".", ":"}
WORDS = ["fn", "let", "if", "else", "while", "for", "in", "return", "true", "false", "null", "and", "or", "not", "break", "continue", "struct"]
MIXED = {"", "a", "\0", "a\0", "\0a", "é", "exactly15bytes!", "14 bytes long!", "日本語"}
LONG = {"a", "b", "c", "d", "a text of more than fifteen bytes"}
FEW = {"x", "y"}
grows = {"one", "two", "three", "four", "five"}
src = "x+=1;if(a==b)&&c->d::e%~f[0]{return!g}"
print([src[i:i + 2] in OPS for i in range(len(src))].count(True), [c for c in src if c in OPS], [c in OPS for c in src].count(False))
print([w for w in "if x else return Return struct structs in inn i n".split(" ") if w in WORDS], sum(w in WORDS for w in WORDS), "" in WORDS, "" in OPS)
print([t in MIXED for t in ["", "a", "\0", "a\0", "\0a", "\0\0", "é", "e", "exactly15bytes!", "exactly15bytes!!", "exactly15bytes", "日本語", "日本", "14 bytes long!"]])
long = "a text of more than fifteen"
print(long + " bytes" in LONG, long in LONG, "a" in LONG, "e" in LONG, [c in FEW for c in "xyz"], "xy"[1] not in FEW)
def grow(w: str) -> bool:
    before = w in grows
    grows.add(w)
    return before or w not in grows
print(grow("one"), grow("six"), grow("six"), "six" in grows, "seven" in grows)
print([w in ("alpha", "beta", "gamma", "delta", "epsilon") for w in ("beta", "eta", "epsilon", "")], [w not in ["alpha", "beta", "gamma", "delta"] for w in ("beta", "eta")])
# global sets: one that only `in`, len() and loops look at, and others that something changes somewhere
FIXED = {"let", "if", "else", "while"}
CHANGED = {"let", "if", "else", "while"}
NAMED = {"let", "if", "else", "while"}
AGAIN = {"let", "if", "else", "while"}
def known(w: str) -> tuple[bool, bool, bool, bool]: return (w in FIXED, w in CHANGED, w in NAMED, w in AGAIN)
def change() -> None: CHANGED.add("for")
def by_name() -> None:
    other = NAMED
    other.discard("if")
def new_one() -> None:
    global AGAIN
    AGAIN = {"nothing", "but", "other", "words"}
print(known("if"), known("for"), known("but"))
change()
by_name()
new_one()
print(known("if"), known("for"), known("but"), len(FIXED), sorted(w for w in FIXED))
# the same in functions: sets that stay and sets that something changes
def inside(words: list[str], more: str) -> list[int]:
    fixed = {"alpha", "beta", "gamma", "delta"}
    grown = {"alpha", "beta", "gamma", "delta"}
    grown.add(more)
    chosen = {"alpha", "beta", "gamma", "delta"} if len(words) > 2 else {"x", "y", "z", "w"}
    twice = {"alpha", "beta", "gamma", "delta"}
    if len(words) > 3: twice = {"x", "y", "z", "omega"}
    n = [0, 0, 0, 0]
    for w in words:
        n[0] += w in fixed
        n[1] += w in grown
        n[2] += w in chosen
        n[3] += w in twice
    for some in [{"alpha", "b", "c", "d"}, {"omega", "f", "g", "h"}]: n.append(sum(w in some for w in words))
    return n + [len(fixed)]
def given(words: set[str], w: str) -> bool: return w in words
print(inside(["alpha", "omega", "x", "gamma"], "omega"), inside(["alpha", "omega"], "x"), given({"a", "b", "c", "d"}, "d"), given({"a", "b", "c", "e"}, "d"))
