# Tuples of two to five words that are taken off stacks (CY_APART in cypra.h), queues, heaps and dictionaries right after they were put there
from collections import deque, OrderedDict
from heapq import heappush, heappop, heapreplace

def stacks(n: int) -> int:
    a, b, c, d, e = [(0, 0)], [(0, 1, 2)], [(0, 1, 2, 3)], [(0, 1, 2, 3, 4)], [(1.5, 2)]
    h = 0
    for i in range(n):
        a.append((i, i * i))
        b.append((i, -i, h % 7))
        c.append((h % 5, i, -h % 11, i ^ 3))
        d.append((i, 1, h % 3, 2, i))
        e.append((i / 2, i))
        x, y = a.pop()
        p, q, r = b.pop()
        s, t, u, v = c.pop()
        w = d.pop()
        f, g = e[-1]
        h = (h * 31 + x + y + p * 3 + q + r + s + t + u * 5 + v + w[0] + w[4] * w[2] + int(f) + g) % 1000003
        if i % 3 == 0: a.append((h, i))
        if i % 5 == 0: e.pop()
    return h + len(a) + len(e) + a[-1][0] + a[len(a) // 2][1]
print(stacks(5000))

def words(n: int) -> str:
    st: list[tuple[str, int]] = []
    out: list[str] = []
    for i in range(n):
        st.append((str(i) * 3, i))
        st.append((chr(97 + i % 26), i))
        t, k = st.pop()
        u, m = st[-1]
        if i % 4 == 0: st.pop()
        out.append(t + u[-1] + str(k - m))
    return "".join(out[-9:]) + str(len(st))
print(words(1000))

class Node:
    def __init__(self, v: int):
        self.v = v
        self.kids: list[Node] = []
def tree(depth: int) -> Node:
    t = Node(depth)
    if depth: t.kids = [tree(depth - 1) for _ in range(3)]
    return t
def search(root: Node) -> tuple[int, int]:
    todo = [(root, 0, 1)]
    total, deepest = 0, 0
    while todo:
        node, d, k = todo.pop()
        total = (total * 3 + node.v * k + d) % 1000003
        deepest = max(deepest, d)
        for i, c in enumerate(node.kids): todo.append((c, d + 1, i + k))
    q = deque([(root, 0)])
    while q:
        node, d = q.popleft()
        total = (total * 7 + node.v + d) % 1000003
        for c in node.kids: q.append((c, d + 1))
        if len(q) > 3 and d % 2:
            node, d = q.pop()
            q.appendleft((node, d))
    return total, deepest
print(search(tree(6)))

def heap(n: int) -> int:
    h: list[tuple[int, int]] = []
    g: list[tuple[float, int, int]] = []
    t = 1
    for i in range(n):
        t = t * 1103515245 % 2147483648 + 12345
        heappush(h, (t % 1000, i))
        heappush(g, (t % 97 / 4, -i, t))
        if i % 3 == 2:
            p, k = heappop(h)
            f, j, s = heapreplace(g, (float(p), k, i))
            t += p * k + int(f * 4) + j + s
    while h:
        p, k = heappop(h)
        t = (t * 3 + p + k) % 1000003
    return t
print(heap(3000))

def table(n: int) -> int:
    d: dict[int, int] = {}
    o = OrderedDict([((0, 0), 0)])
    t = 0
    for i in range(n):
        d[i * 7 % 101] = i
        o[(i % 13, i % 7)] = i
        if i % 2:
            k, v = d.popitem()
            (a, b), c = o.popitem(last=i % 4 == 1)
            t = (t * 5 + k * v + a - b + c) % 1000003
    return t + len(d) + len(o)
print(table(2000))
