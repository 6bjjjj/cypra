# Objects without a header lie on multiples of 8: enums of up to 8 variants use three bits of a reference, larger ones four (cgen/enums.rs)
import gc

enum Tree:
    Leaf
    Num(value: int)
    Pair(op: u8, left: Tree, right: Tree)
    Named(name: str, body: Tree)
    Few(a: i32, b: i32, c: i32, d: i32, e: i32)
    Three(a: Tree, b: Tree, c: Tree)
    Flag(on: bool)
    Last(x: float, rest: Tree)

enum Wide:
    A(l: Wide, r: Wide, n: int)
    B(n: int)
    C
    D(l: Wide)
    E(s: str, l: Wide)
    F(x: float)
    G(a: i32, b: Wide, c: Wide)
    H(b: bool)
    I(l: Wide, r: Wide)
    J(n: u8, l: Wide, r: Wide)

class Node:
    item: i32
    left: Node? = None
    right: Node? = None

class Link:
    value: int
    next: Link? = None

def tree(n: int) -> Tree:
    match n % 8:
        case 0: return Tree.Leaf
        case 1: return Tree.Num(n)
        case 2: return Tree.Pair(u8(n % 256), tree(n // 2), tree(n // 3))
        case 3: return Tree.Named(f"the name of number {n}", tree(n // 2))
        case 4: return Tree.Few(i32(n), i32(1), i32(2), i32(3), i32(4))
        case 5: return Tree.Three(tree(n // 2), tree(n // 3), tree(n // 4))
        case 6: return Tree.Flag(n % 3 == 0)
        case _: return Tree.Last(n / 4, tree(n - 5))

def add(t: Tree) -> int:
    match t:
        case Leaf: return 1
        case Num(v): return v
        case Pair(op, l, r): return int(op) + 2 * add(l) + add(r)
        case Named(name, body): return len(name) + add(body)
        case Few(a, b, c, d, e): return int(a) + int(b) + int(c) + int(d) + int(e)
        case Three(a, b, c): return add(a) + 3 * add(b) + 5 * add(c)
        case Flag(on): return 7 if on else 8
        case Last(x, rest): return int(x * 4) + add(rest)

def wide(n: int) -> Wide:
    if n < 2: return Wide.C
    match n % 9:
        case 0: return Wide.A(wide(n // 2), wide(n // 3), n)
        case 1: return Wide.B(n)
        case 2: return Wide.D(wide(n // 2))
        case 3: return Wide.E(f"text {n}", wide(n - 7))
        case 4: return Wide.F(n / 2)
        case 5: return Wide.G(i32(n), wide(n // 4), wide(n // 5))
        case 6: return Wide.H(True)
        case 7: return Wide.I(wide(n // 2), wide(n - 9))
        case _: return Wide.J(u8(n % 200), wide(n // 2), wide(n // 6))

def add_wide(t: Wide) -> int:
    match t:
        case A(l, r, n): return add_wide(l) + add_wide(r) + n
        case B(n): return n
        case C: return 1
        case D(l): return 2 + add_wide(l)
        case E(s, l): return len(s) + add_wide(l)
        case F(x): return int(x)
        case G(a, b, c): return int(a) + add_wide(b) + add_wide(c)
        case H(b): return 5 if b else 6
        case I(l, r): return add_wide(l) - add_wide(r)
        case J(n, l, r): return int(n) + add_wide(l) + add_wide(r)

def build(item: int, depth: int) -> Node:
    node = Node(i32(item))
    if depth > 0:
        step = 1 << (depth - 1)
        node.left = build(item - step, depth - 1)
        node.right = build(item + step, depth - 1)
    return node

def total(node: Node) -> int:
    n = int(node.item) + 1
    if node.left: n += total(node.left)
    if node.right: n += total(node.right)
    return n

def chain(n: int) -> int:
    first = Link(0)
    at = first
    for i in range(1, n):
        x = Link(i)
        at.next = x
        at = x
    s = 0
    walk: Link? = first
    while walk:
        s += walk.value
        walk = walk.next
    return s

trees = [tree(i) for i in range(3000)]
wides = [wide(i) for i in range(3000)]
# the same region again and again, with the tree of the last round larger, smaller or of the same size
print([total(build(i, 10 + i % 7)) for i in range(20)])
for i in range(6): print(total(build(0, 17)), chain(200000 - i))
gc.collect()
print(sum([add(t) for t in trees]), sum([add_wide(t) for t in wides]))
print(trees[2], trees[8], trees[13], trees[15], trees[4], trees[6])
print(wides[2], wides[9], wides[8])
print(trees[2] == tree(2), trees[2] == tree(10), wides[9] == wide(9), trees[8] == Tree.Leaf)
shared = {trees[i]: i for i in range(100)}
print(len(shared), shared[tree(99)], shared[tree(50)])
