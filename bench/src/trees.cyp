class Tree:
    left: Tree?
    right: Tree?
def make(d: int) -> Tree:
    return Tree(None, None) if d == 0 else Tree(make(d - 1), make(d - 1))
def check(t: Tree) -> int:
    l = t.left
    r = t.right
    return 1 if l is None or r is None else 1 + check(l) + check(r)
def main():
    n = 18
    print("stretch", check(make(n + 1)))
    long = make(n)
    for d in range(4, n + 1, 4):
        it = 1 << (n - d + 4)
        c = 0
        for i in range(it): c += check(make(d))
        print(it, d, c)
    print("long", check(long))
