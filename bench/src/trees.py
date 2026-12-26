class Tree:
    __slots__ = ("left", "right")
    def __init__(self, l, r):
        self.left = l
        self.right = r
def make(d):
    return Tree(None, None) if d == 0 else Tree(make(d - 1), make(d - 1))
def check(t):
    return 1 if t.left is None else 1 + check(t.left) + check(t.right)
n = 18
print("stretch", check(make(n + 1)))
long = make(n)
for d in range(4, n + 1, 4):
    it = 1 << (n - d + 4)
    c = 0
    for i in range(it): c += check(make(d))
    print(it, d, c)
print("long", check(long))
