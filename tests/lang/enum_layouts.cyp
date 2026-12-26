# Enums are stored in several ways (compiler: cgen/enums.rs): as a number, as a value of a few words, as a reference with the variant in
# its low bits, or as a reference to an object with a type id. None of this can be seen from a program.

enum Color: Red, Green, Blue

struct Point:
    x: i32
    y: i32

struct Name:
    text: str
    size: u8

struct Empty:
    def __len__(self) -> int: return 0

# --- numbers only: the tag shares a word with the small ones
enum Num:
    Zero
    A(v: i8)
    B(v: u8, w: i8, x: i16)
    C(v: u16, w: u32)
    D(v: int)
    E(a: u8, b: i16, c: i32, d: int)
    F(a: f32, b: bool, c: f32)
    G(a: float, b: bool)
    H(v: u64)
    I(c: Color, d: Color, p: Point)

# --- pointers and numbers
enum Mix:
    Nothing
    Text(s: str)
    Both(s: str, n: int)
    Two(s: str, t: str)
    Rows(rows: list[int], n: i32)
    Table(d: dict[str, int])
    Maybe(s: str?, n: int?)

# --- the tag lies in the low bits of the pointer: three words would become two
enum Event:
    Tick
    Move(id: i32, dx: i16, dy: i16)
    Say(id: i32, text: str)
    Quit(id: i32, code: u8)

# --- payloads with parts of their own
enum Deep:
    Pair(p: (int, str))
    At(p: Point, n: Name)
    Opt(p: (str, u8)?, c: Color?)
    In(n: Num)
    On(m: Mix?)
    No(e: Empty, t: tuple[()], c: Color)

# --- too large for a value
enum Large:
    Few(n: int)
    Many(a: int, b: int, c: int, d: int, e: str, f: str, g: str, h: float)

# --- more variants than a reference has room for
enum Op:
    Push(n: int, next: Op?)
    Pop(next: Op?)
    Add(next: Op?)
    Sub(next: Op?)
    Mul(next: Op?)
    Div(next: Op?)
    Mod(next: Op?)
    Neg(next: Op?)
    Dup(next: Op?)
    Swap(next: Op?)
    Rot(next: Op?)
    Over(next: Op?)
    Print(next: Op?)
    Read(next: Op?)
    Jump(at: i32, next: Op?)
    Call(name: str, args: u8, next: Op?)
    Ret
    Halt

# --- a tree: references to objects of different sizes
enum Tree:
    Leaf
    Tip(v: int)
    Small(v: u8, w: bool)
    Fork(l: Tree, r: Tree)
    Tagged(kind: u8, l: Tree, r: Tree, name: str)
    Named(name: str, of: Tree?)
    Wide(a: i16, b: float, c: i16, d: Tree, e: i16, f: (u8, Tree))

    def total(self) -> int:
        match self:
            case Leaf: return 0
            case Tip(v): return v
            case Small(v, w): return v + (1 if w else 0)
            case Fork(l, r): return l.total() + r.total()
            case Tagged(kind, l, r, name): return kind + l.total() * 2 + r.total() + len(name)
            case Named(name, of): return len(name) + (of.total() if of is not None else 0)
            case Wide(a, b, c, d, e, f): return a + int(b) + c + d.total() + e + f[0] + f[1].total()

def big(n: int) -> Tree:
    if n == 0: return Tree.Leaf
    if n % 5 == 1: return Tree.Tip(n)
    if n % 5 == 2: return Tree.Small(u8(n % 200), n % 3 == 0)
    if n % 5 == 3: return Tree.Tagged(u8(n % 7), big(n // 2), big(n // 3), "n" * (n % 4))
    if n % 5 == 4: return Tree.Named(str(n), big(n - 1))
    return Tree.Wide(i16(-n % 100), n / 2, i16(n % 90), big(n // 5), -3, (u8(n % 256), Tree.Fork(big(n // 7), Tree.Tip(1))))

def nums() -> list[Num]:
    return [Num.Zero, Num.A(-128), Num.A(127), Num.B(255, -1, -32768), Num.C(65535, 4294967295), Num.D(-9223372036854775808), Num.D(9223372036854775807),
            Num.E(200, -2, -3, -4), Num.F(1.5, True, -0.25), Num.F(-0.0, False, 3.0), Num.G(1e300, True), Num.G(-1e-300, False), Num.H(18446744073709551615),
            Num.I(Color.Blue, Color.Red, Point(-1, 2147483647))]

def show(x: Num) -> str:
    match x:
        case Zero: return "zero"
        case A(v): return f"a{v}"
        case B(v, w, x): return f"b{v} {w} {x}"
        case C(v, w): return f"c{v} {w}"
        case D(v): return f"d{v}"
        case E(a, b, c, d): return f"e{a} {b} {c} {d}"
        case F(a, b, c): return f"f{a} {b} {c}"
        case G(a, b): return f"g{a} {b}"
        case H(v): return f"h{v}"
        case I(c, d, p): return f"i{c} {d} {p} {p.y}"

def mixes() -> list[Mix]:
    return [Mix.Nothing, Mix.Text(""), Mix.Text("a" + str(1)), Mix.Both("b", -5), Mix.Two("c", "d" * 3), Mix.Rows([1, 2], -7), Mix.Table({"k": 1}), Mix.Maybe(None, None),
            Mix.Maybe("m", 0)]

def events(n: int) -> list[Event]:
    out: list[Event] = []
    for i in range(n):
        if i % 4 == 0: out.append(Event.Move(i32(i), i16(-i), i16(i * 2)))
        elif i % 4 == 1: out.append(Event.Say(i32(i), "say " + str(i)))
        elif i % 4 == 2: out.append(Event.Quit(i32(-i), u8(i % 256)))
        else: out.append(Event.Tick)
    return out

def weight(e: Event) -> int:
    match e:
        case Tick: return 1
        case Move(id, dx, dy): return id + dx + dy
        case Say(id, text): return id + len(text) + ord(text[0])
        case Quit(id, code): return id + code

def deeps() -> list[Deep]:
    return [Deep.Pair((-3, "x")), Deep.At(Point(1, 2), Name("n", 9)), Deep.Opt(None, None), Deep.Opt(("s", 8), Color.Green), Deep.In(Num.F(2.5, True, 1.0)), Deep.In(Num.Zero),
            Deep.On(None), Deep.On(Mix.Nothing), Deep.On(Mix.Both("q", 4)), Deep.No(Empty(), (), Color.Blue)]

def look(d: Deep) -> str:
    match d:
        case Pair((n, s)): return f"{n}{s}"
        case At(p, n): return f"{p.x + p.y} {n.text}{n.size}"
        case Opt(None, c): return f"none {c}"
        case Opt(p, None): return f"{p}"
        case Opt(p, c): return f"{p![0]} {c}"
        case In(F(a, b, _)) if b: return f"f {a}"
        case In(n): return show(n)
        case On(None): return "no mix"
        case On(Both(s, n) as m): return f"{s} {n} {m}"
        case On(m): return f"mix {m}"
        case No(e, t, c): return f"{len(e)} {len(t)} {c}"

def main():
    for x in nums(): print(x, show(x), end="; ")
    print()
    a, b = nums(), nums()
    print(a == b, [i for i in range(len(a)) for j in range(len(b)) if a[i] == b[j] and i != j], a[0] != b[1])
    print(len({x for x in a + b}), [b.index(x) for x in a], hash(a[3]) == hash(b[3]), hash(Num.A(1)) == hash(Num.D(1)))
    print(Num.G(0.0, True) == Num.G(-0.0, True), Num.G(float("nan"), True) == Num.G(float("nan"), True))

    m = mixes()
    print(m)
    print(m == mixes(), m[5] == m[4], m[7] == Mix.Maybe(None, 0), Mix.Text("a1") in m, m.count(Mix.Text("a1")))
    match m[5]:
        case Rows(rows, n): rows.append(int(n))
        case _: pass
    print(m[5], m == mixes())

    ev = events(1000)
    print(sum([weight(e) for e in ev]), ev[:5], ev[997:])
    d = {e: i for i, e in enumerate(ev)}
    print(len(d), d[Event.Say(1, "say 1")], d[Event.Tick], Event.Move(1, 1, 1) in d, d.get(Event.Quit(-2, 2)), d.get(Event.Quit(-2, 3)))

    for x in deeps(): print(x, "|", look(x))
    print(deeps() == deeps(), len([x for x in deeps() for y in deeps() if x == y]))

    big_ones = [Large.Few(1), Large.Many(1, 2, 3, 4, "e", "f", "g", 0.5)]
    print(big_ones, big_ones == [Large.Few(1), Large.Many(1, 2, 3, 4, "e", "f", "g", 0.5)], big_ones[1] == Large.Many(1, 2, 3, 4, "e", "f", "h", 0.5))

    code: Op? = Op.Halt
    for k in range(6):
        code = Op.Push(k, code) if k % 2 == 0 else Op.Call("f" + str(k), u8(k), Op.Jump(i32(-k), code))
    print(code)
    steps = 0
    while code is not None:
        match code:
            case Push(n, next):
                steps += n
                code = next
            case Call(name, args, next):
                steps += len(name) + args
                code = next
            case Jump(at, next):
                steps += at
                code = next
            case _: code = None
    print(steps)

    t = big(97)
    print(t.total(), t == big(97), t == big(98), hash(t) == hash(big(97)))
    print(big(23))
    all = [big(i) for i in range(300)]
    print(sum([x.total() for x in all]), len(set(all)), all[17] is all[17], all[17] is big(17), Tree.Leaf is Tree.Leaf)
main()
