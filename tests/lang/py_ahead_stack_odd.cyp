# Odd uses of a stack in 'while stack:' (compiler/src/cgen/ahead.rs, next_on_stack): exchanged, looked at by its own elements, in a generator, a nested function and try
N = 70000
class Box:
    def __init__(self, n: int): self.n = n; self.items: list[int] = [n, n + 1]
class Holder:
    def __init__(self): self.boxes: list[Box | None] = [Box(k) if k % 7 else None for k in range(N)]; self.todo: list[int] = []
    def run(self, first: list[int]) -> int:
        self.todo = first
        total = 0
        while self.todo:
            k = self.todo.pop()
            b = self.boxes[k]
            if b is None: continue
            total += b.n + b.items[k % 2]
            if k == 5000: self.todo = [1, 2, 3]
            if k == 2: self.boxes = [Box(3)] * 4
        return total
print(Holder().run([k * 7919 % N for k in range(N)] + [5000, 9, 70 - N]))
# a stack of stacks, and the list that is looked at is the stack itself
def nested(stack: list[list[int]], w: list[int]) -> int:
    t = 0
    while stack:
        top = stack.pop()
        while top:
            t += w[top.pop()]
            if t % 97 == 0 and top: stack.append(top[:1])
    return t
w = [k % 11 for k in range(N)]
print(nested([[(i * j) % N for j in range(i % 9)] for i in range(5000)], w))
def own(s: list[int]) -> int:
    t = 0
    while len(s) > 1:
        i = s.pop()
        t += s[i % len(s)]
        if i % 3 == 0: s.pop(0) if len(s) < 50 else s.pop()
    return t
print(own([k * 31 % 1000 for k in range(N)]))
# in a generator, in a nested function, in try, with a global that is None at first
seen: list[bool] | None = None
def gen(stack: list[int], table: list[list[int]]):
    while stack:
        i = stack.pop()
        yield table[i][0]
        if i == 77: stack.append(N - 1)
table = [[k * 3 % 101] for k in range(N)]
print(sum(gen([k * 13 % N for k in range(3000)], table)))
def outer(n: int) -> int:
    stack = list(range(n)); hits = [0] * N
    def step() -> int:
        nonlocal stack
        i = stack.pop(); hits[(i * 7) % N] += 1
        if i == 10: stack = [3, 4]
        return i
    t = 0
    while stack: t += step()
    return t * 1000 + max(hits)
print(outer(60000))
def tried(stack: list[int], big: list[int]) -> int:
    t = 0
    while stack:
        i = stack.pop()
        try: t += big[big[i]]
        except IndexError: t -= 1; big = big + [0]
    return t
print(tried([N - k for k in range(500)] + [3] * 10, [(k * 17) % (N + 40) for k in range(N)]))
# small numbers, floats and tuples of texts as elements
def small(stack: list[tuple[str, float, int]], d: dict[str, list[int]], x: list[float]) -> float:
    t = 0.0
    while stack:
        name, f, i = stack.pop()
        t += f * x[i] + d[name][int(f) % 2]
    return t
d = {f"name of number {k}": [k, 2 * k] for k in range(40000)}
print(small([(f"name of number {k * 77 % 40000}", k / 2, k) for k in range(40000)], d, [1.5] * N))
