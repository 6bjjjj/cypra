class Pair[A, B]:
    a: A
    b: B
    def swap(self) -> Pair[B, A]: return Pair(self.b, self.a)
p = Pair(1, "x")
print(p, p.swap(), p.swap().swap().a + 1)

class LinkedList[T]:
    class_size: int = 0
    head: LNode[T]? = None
    def add(self, v: T):
        self.head = LNode(v, self.head)
        self.class_size += 1
    def __iter__(self):
        cur = self.head
        while cur:
            yield cur.value
            cur = cur.next
    def map[U](self, f: fn(T) -> U) -> LinkedList[U]:
        out = LinkedList[U]()
        for x in self: out.add(f(x))
        return out
    def __len__(self): return self.class_size
class LNode[T]:
    value: T
    next: LNode[T]? = None
ll = LinkedList[int]()
for i in range(4): ll.add(i)
print(list(ll), len(ll), list(ll.map(lambda x: f"<{x}>")), sum(ll), 2 in list(ll))

class Matrix:
    rows: int
    cols: int
    data: list[float]
    @staticmethod
    def identity(n: int) -> Matrix:
        m = Matrix(n, n, [0.0] * (n * n))
        for i in range(n): m[i, i] = 1
        return m
    def __getitem__(self, ij: (int, int)) -> float: return self.data[ij[0] * self.cols + ij[1]]
    def __setitem__(self, ij: (int, int), v: float): self.data[ij[0] * self.cols + ij[1]] = v
    def __matmul__(self, o: Matrix) -> Matrix:
        r = Matrix(self.rows, o.cols, [0.0] * (self.rows * o.cols))
        for i in range(self.rows):
            for j in range(o.cols):
                for k in range(self.cols): r[i, j] += self[i, k] * o[k, j]
        return r
m = Matrix.identity(2)
m[0, 1] = 5
print((m @ m).data, m[0, 1])

class LRU[K, V]:
    cap: int
    d: dict[K, V]
    def get(self, k: K) -> V?:
        if k not in self.d: return None
        v = self.d.pop(k)
        self.d[k] = v
        return v
    def put(self, k: K, v: V):
        if k in self.d: self.d.pop(k)
        elif len(self.d) >= self.cap:
            for old in self.d.keys():
                self.d.pop(old)
                break
        self.d[k] = v
c = LRU[str, int](2, {})
c.put("a", 1)
c.put("b", 2)
c.get("a")
c.put("c", 3)
print(c.d, c.get("b"), c.get("a") ?? 0)

def memo[A, R](f: fn(A) -> R) -> fn(A) -> R:
    cache: dict[A, R] = {}
    def g(x: A) -> R:
        if x not in cache: cache[x] = f(x)
        return cache[x]
    return g
calls = [0]
def slow(x: int) -> int:
    calls[0] += 1
    return x * x
fast = memo(slow)
print(fast(4), fast(4), fast(5), calls)

def reduce(f, xs, init):
    acc = init
    for x in xs: acc = f(acc, x)
    return acc
print(reduce(lambda a, b: a * b, [1, 2, 3, 4], 1), reduce(lambda a, b: a + str(b), [1, 2], ""))
def pipeline(x, *fs: fn(int) -> int):
    for f in fs: x = f(x)
    return x
print(pipeline(3, lambda x: x + 1, lambda x: x * 2))
class Account:
    owner: str
    balance: float = 0
    log: list[str] = []
    def deposit(self, amt: float) -> Account:
        if amt <= 0: raise ValueError("bad amount")
        self.balance += amt
        self.log.append(f"+{amt}")
        return self
a1 = Account("ali")
a2 = Account("sara", 10)
a1.deposit(5).deposit(2.5)
print(a1, a2)
class Shape:
    def area(self) -> float: raise NotImplementedError("area")
    def scale(self, k: float) -> Shape: return self
class Rect(Shape):
    w: float
    h: float
    def area(self): return self.w * self.h
    def scale(self, k: float) -> Shape: return Rect(self.w * k, self.h * k)
r: Shape = Rect(2, 3)
print(r.scale(2).area(), r)
if isinstance(r, Rect): print("w is", r.w)
def describe(x):
    if isinstance(x, int): return f"int {x + 1}"
    elif isinstance(x, str): return "str " + x.upper()
    elif isinstance(x, list): return f"list of {len(x)}"
    return "?"
print(describe(1), describe("a"), describe([1, 2]), describe(2.5))
s: set[(int, int)] = set()
s.add((1, 2))
print((1, 2) in s, (2, 1) in s, s)
opt: list[int?] = [1, None, 3]
print([x ?? 0 for x in opt], sum(x for x in opt if x is not None))
names = {"b": 2, "a": 1}
for k in sorted(names): print(k, names[k], end=" ")
print()
t = [("x", 1), ("y", 2)]
d2 = dict(t)
print(d2, {v: k for k, v in d2.items()}, list(d2.items())[0])
x: int? = None
print(x, x is None, (x ?? 5) + 1)
x = 7
print(x + 1, f"{x}")
def first_big(xs: list[int], lim: int) -> int?: return next((x for x in xs if x > lim), None)
print(first_big([1, 5, 9], 4), first_big([1], 4))
big = u64(1) << 63
print(big, u32(7) >> 1, i32(-5) // 2, u8(200) & 15, f32(0.1), f32(0.1) + f32(0.2))
print(-7 // 2, -7 % 5, 7 % -5, -2 ** 2, (-2) ** 3, 10 ** 18, 0 ** 0)
