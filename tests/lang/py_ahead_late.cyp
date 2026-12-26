# Memory is fetched ahead of time also through a field that a method other than __init__ assigns (compiler/src/cgen/ahead.rs, field_at). The field may be
# missing, may be replaced in the middle of the loop, and what it names may be too short: nothing of that may differ from Python.
from collections import deque

N = 80000

class Graph:
    def __init__(self, n: int, seed: int):
        self.n = n
        self.adj: list[list[int]] = [[] for _ in range(n)]
        r = seed
        for v in range(1, n): self.link(v, v - 1)
        for v in range(n):
            r = (r * 1103515245 + 12345) % 2147483648
            u = v + (r >> 8) % 2000 - 1000
            if 0 <= u < n and u != v: self.link(u, v)
    def link(self, u: int, v: int):
        self.adj[u].append(v)
        self.adj[v].append(u)

class Search:
    def __init__(self, name: str): self.name = name
    def prepare(self, n: int, seed: int): self.graph = Graph(n, seed)

    def distance(self, start: int, target: int) -> int:
        seen = [False] * N
        seen[start] = True
        queue = deque([(start, 0)])
        while queue:
            v, dist = queue.popleft()
            for w in self.graph.adj[v]:
                if w == target: return dist + 1
                if not seen[w]:
                    seen[w] = True
                    queue.append((w, dist + 1))
        return -1

    # the graph changes while elements of the old one wait in the queue
    def exchange(self, after: int, other: Graph) -> int:
        seen = [False] * N
        queue = deque([(0, 0)])
        total = 0
        while queue:
            v, dist = queue.popleft()
            total += 1
            if total == after: self.graph = other
            for w in self.graph.adj[v]:
                if not seen[w]:
                    seen[w] = True
                    queue.append((w, dist + 1))
        return total

    # many elements wait, and the field is missing at the first use
    def missing(self) -> int:
        queue = deque([(i * 7919 % N, i) for i in range(N)])
        total = 0
        while queue:
            v, dist = queue.popleft()
            total += len(self.graph.adj[v]) + dist
        return total

s = Search("a")
try: print(s.missing())
except AttributeError as e: print("AttributeError", e)
try: print(s.distance(0, 5))
except AttributeError as e: print("AttributeError", e)
s.prepare(N, 1)
print(s.distance(0, N - 1), s.distance(N - 1, 0), s.distance(17, 17), s.missing())
print(s.exchange(1000, Graph(N, 2)), s.distance(0, N - 1))
try: print(s.exchange(500, Graph(900, 3)))
except IndexError as e: print("IndexError", e)
try: print(s.missing())
except IndexError as e: print("IndexError", e)

# objects of a list, of which some lack the field
class Owner:
    def __init__(self, value: int): self.value = value
class Item:
    def __init__(self, key: int): self.key = key
    def give(self, o: Owner): self.owner = o

owners = [Owner(i * 3) for i in range(N)]
items = [Item(i) for i in range(N)]
for i in range(N): items[i].give(owners[i * 7919 % N])
def total(order: list[int]) -> int:
    t = 0
    for i in order: t += items[i].owner.value
    return t
order = [i * 4273 % N for i in range(N)]
print(total(order))
items.append(Item(-1))
order.append(N)
try: print(total(order))
except AttributeError as e: print("AttributeError", e)
order[-1] = 0
print(total(order))
