# Enums that travel between threads: small ones by value, trees by reference, with texts, lists and objects in them
class Tag:
    name: str
    n: int

enum Msg:
    Stop
    Job(id: int, text: str)
    Many(xs: list[int], tag: Tag)
    Pair(a: i16, b: u8, c: f32)

enum Tree:
    Leaf
    Tip(v: i32, name: str)
    Fork(kind: u8, l: Tree, r: Tree)
    List(items: list[Tree])

enum Answer[T]:
    Good(value: T)
    Bad(why: str)

def grow(d: int, n: int) -> Tree:
    if d == 0: return Tree.Leaf if n % 3 == 0 else Tree.Tip(i32(n), "t" * (n % 30))
    if n % 5 == 0: return Tree.List([grow(d - 1, n + i) for i in range(3)])
    return Tree.Fork(u8(n % 256), grow(d - 1, n + 1), grow(d - 1, n + 2))
def size(t: Tree) -> int:
    match t:
        case Leaf: return 1
        case Tip(v, name): return v + len(name)
        case Fork(kind, l, r): return kind + size(l) + size(r)
        case List(items): return sum([size(x) for x in items])

def message(i: int) -> Msg:
    if i % 4 == 0: return Msg.Job(i, f"job {i}")
    if i % 4 == 1: return Msg.Many([i] * 3, Tag("t" + str(i), i))
    if i % 4 == 2: return Msg.Pair(i16(-i), u8(i), f32(i) / f32(4))
    return Msg.Stop

def send(ch: Channel[Msg], n: int) -> int:
    for i in range(n): ch.send(message(i))
    ch.close()
    return n
def work(m: Msg, t: Tree) -> Answer[Tree]:
    match m:
        case Job(id, text): return Answer.Good(Tree.Fork(1, t, Tree.Tip(i32(id), text)))
        case Many(xs, tag): return Answer.Good(Tree.List([t] * len(xs)))
        case Pair(a, b, c): return Answer.Bad(f"{a} {b} {c}")
        case Stop: raise ValueError("stop")

def main():
    ch = Channel[Msg](4)
    task = spawn send(ch, 10)
    for m in ch: print(m)
    print(task.join())
    t = grow(5, 7)
    jobs = [spawn work(message(i), t) for i in range(4)]
    for j in jobs:
        try:
            match j.join():
                case Good(x): print(size(x), size(t))
                case Bad(why): print("bad", why)
        except ValueError as e: print("error", e)
    trees = parallel [grow(6, i) for i in range(50)]
    print(sum([size(x) for x in trees]), trees[3] == grow(6, 3), trees[3] == grow(6, 4), trees[0])
    total = 0
    parallel for i in range(200): total += size(grow(4, i)) + size(trees[i % 50])
    print(total)
    opts = parallel [message(i) if i % 3 == 0 else None for i in range(12)]
    print(opts)
main()
