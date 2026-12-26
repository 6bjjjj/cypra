# Values of small enums in every kind of variable, container and function
import json
from dataclasses import dataclass

enum Token:
    End
    Number(v: float)
    Name(text: str)
    Sign(c: str, line: i32)

    def is_end(self) -> bool:
        match self:
            case End: return True
            case _: return False
    def label(self) -> str:
        match self:
            case End: return "end"
            case Number(v): return f"{v:.2f}"
            case Name(t) | Sign(t, _): return t
    def next(self) -> Token: return Token.Number(1) if self.is_end() else Token.End
    def __bool__(self) -> bool: return not self.is_end()

enum Result[T]:
    Ok(value: T)
    Err(reason: str)

    def get(self, other: T) -> T:
        match self:
            case Ok(v): return v
            case Err(_): return other

enum Rank:
    Low(n: int)
    High(n: int)
    def key(self) -> int:
        match self:
            case Low(n): return n
            case High(n): return 1000 + n
    def __lt__(self, o: Rank) -> bool: return self.key() < o.key()
    def __eq__(self, o: Rank) -> bool: return self.key() == o.key()
    def __hash__(self) -> int: return self.key()
    def __str__(self) -> str: return f"<{self.key()}>"

class Box:
    tok: Token
    old: Token? = None
    seen: list[Token]
    def __init__(self, t: Token):
        self.tok = t
        self.seen = [t]
    def put(self, t: Token):
        self.old = self.tok
        self.tok = t
        self.seen.append(t)
        self.last = t                  # an attribute that not every box has

@dataclass
class Pair:
    a: Token
    b: Token?

struct Slot:
    t: Token
    n: int

current: Token = Token.End
history: list[Token] = []

def scan(text: str) -> list[Token]:
    out: list[Token] = []
    for w in text.split():
        if w[0].isdigit(): out.append(Token.Number(float(w)))
        elif w.isalpha(): out.append(Token.Name(w))
        else: out.append(Token.Sign(w, i32(len(out))))
    out.append(Token.End)
    return out

def tokens(text: str):
    for t in scan(text): yield t
    yield Token.Name("last")

def divide(a: int, b: int) -> Result[int]:
    if b == 0: return Result.Err(f"{a} / 0")
    return Result.Ok(a // b)

def half(x: float) -> Result[float]: return Result.Ok(x / 2) if x > 0 else Result[float].Err("negative")

def find(ts: list[Token], text: str) -> Token?:
    for t in ts:
        if t.label() == text: return t
    return None

def default(t: Token = Token.Name("default")) -> str: return t.label()

def first[T](xs: list[T]) -> T?: return xs[0] if xs else None

def set_current(t: Token):
    global current
    history.append(current)
    current = t

def main():
    ts = scan("a = 1.5 + bc ( 20 )")
    print([t.label() for t in ts], len([t for t in ts if t]))

    # optionals
    x = find(ts, "bc")
    y = find(ts, "zz")
    print(x, y, x is None, y is None, x == Token.Name("bc"), x == y, (y ?? Token.End).label(), x!.label(), x?.label(), y?.label())
    if x: print("true", x.label())
    e: Token? = Token.End
    print("end is false" if not e or not e! else "?", e is not None, e)
    try: print(y!)
    except NoneError as n: print(repr(n))
    opts: list[Token?] = [None, Token.End, Token.Number(2), None]
    print(opts, [o is None for o in opts], opts.count(None), opts == [None, Token.End, Token.Number(2), None])
    for o in opts:
        match o:
            case None: print("none", end=" ")
            case End: print("end", end=" ")
            case Number(v): print(v, end=" ")
            case _: print("other", end=" ")
    print()

    # lists
    ls = ts[:3] * 2 + [Token.End]
    ls.insert(1, Token.Sign("!", 9))
    ls[0] = Token.Number(-1)
    popped = ls.pop(2)
    ls.remove(Token.End)
    ls.reverse()
    del ls[0]
    ls.extend(ts[-2:])
    print(ls, popped, ls.pop(), ls[::2], ls.index(Token.Sign("!", 9)))
    grid = [[Token.End] * 2 for _ in range(2)]
    grid[1][0] = Token.Name("g")
    print(grid, first(grid[1]), first(scan("")[:0]))
    a, *rest = ts
    print(a, len(rest), max([len(t.label()) for t in rest]), sorted(ts, key=lambda t: t.label())[:3])

    # dicts and sets
    where: dict[Token, list[int]] = {}
    for i, t in enumerate(ts + ts): where.setdefault(t, []).append(i)
    print(where)
    names = {"x": Token.Name("x"), "n": Token.Number(3)}
    names["e"] = names.pop("n")
    print(names, names.get("q"), names.get("x"), names["e"].label(), list(names.values()))
    s = {t for t in ts}
    s.add(Token.End)
    s.discard(Token.Name("a"))
    print(len(s), Token.Name("a") in s, Token.Number(20) in s, s - {Token.End} == s)

    # objects, structs, tuples
    b = Box(ts[0])
    try: print(b.last)
    except AttributeError as err: print(err)
    b.put(Token.Number(7))
    b.put(Token.Sign("-", 1))
    print(b.tok, b.old, b.last, len(b.seen), hasattr(b, "last"))
    print(Pair(Token.End, None), Pair(Token.End, None) == Pair(Token.End, None), Pair(ts[0], ts[1]) == Pair(ts[0], ts[2]))
    sl = Slot(Token.Name("s"), 1)
    copy = sl
    copy.t = Token.End
    print(sl, copy, sl == copy, (Token.End, 1) == (Token.End, 1), (Token.Number(1), "a"))

    # closures, generators, lambdas
    last = Token.End
    def remember(t: Token):
        nonlocal last
        last = t
    for t in tokens("p 1"): remember(t)
    print(last, [t.label() for t in tokens("q")], default(), default(Token.End))
    fs = [lambda t=t: t.label() for t in ts[:2]]
    print([f() for f in fs], list(map(Token.label, ts[:2])))
    it = iter(ts)
    print(next(it), next(it), next(iter(ts[:0]), None))

    # results
    rs = [divide(7, 2), divide(1, 0), divide(-9, 3)]
    print(rs, [r.get(-1) for r in rs], half(3), half(-1), half(5).get(0))
    nested = Result.Ok(Result[int].Err("in"))
    print(nested)
    match nested:
        case Ok(Err(why)): print("inner", why)
        case _: print("?")
    lists: Result[list[int]] = Result.Ok([1, 2])
    match lists:
        case Ok(v): v.append(3)
        case Err(_): pass
    print(lists)

    # methods with a meaning
    ranks = [Rank.High(1), Rank.Low(5), Rank.High(-999), Rank.Low(1)]
    print(sorted(ranks), min(ranks), Rank.Low(1000) == Rank.High(0), len(set(ranks)), f"{ranks[0]}")

    # module variables
    set_current(Token.Name("one"))
    set_current(Token.Name("two"))
    print(current, history)

    # errors keep their values
    try:
        for t in ts:
            current2 = t
            if t.label() == "+": raise ValueError(t.label())
    except ValueError as err: print(err, current2)

    js = json.loads('{"a": [1, 2.5, "x", null, true, {"b": []}], "c": -3}')
    print(js, js["a"][1], js["c"].as_int() + 1, js == json.loads(json.dumps(js)), [type(q) for q in js["a"]][:1], json.dumps(js["a"]))

    print(ts[0].next(), Token.End.next().next(), type(ts[0]), repr(ts[1]), f"{ts[2]!r:>20}|", str(Token.End))
main()
