# The next elements of a stack are known, so what a round will need of them is fetched ahead of time (compiler/src/cgen/ahead.rs, next_on_stack). The stack may
# get shorter or longer, may be exchanged or emptied in the middle of a round, and may hold numbers that are no index: nothing of that may differ from Python.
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
    def __init__(self, graph: Graph):
        self.graph = graph
        self.stack: list[int] = []
        self.seen = [False] * graph.n

    # tuples, marked when they are taken
    def shortest(self, start: int, target: int) -> int:
        seen = [False] * self.graph.n
        stack = [(start, 0)]
        best = 1 << 30
        while stack:
            v, dist = stack.pop()
            if seen[v] or dist >= best: continue
            seen[v] = True
            for w in self.graph.adj[v]:
                if w == target: best = min(best, dist + 1)
                elif not seen[w]: stack.append((w, dist + 1))
        return best

    # numbers in a field, marked when they are put there
    def reach(self, start: int) -> int:
        self.stack.append(start)
        self.seen[start] = True
        total = 0
        while len(self.stack) > 0:
            v = self.stack.pop(-1)
            total = (total * 31 + v) % 1000003
            for w in self.graph.adj[v]:
                if not self.seen[w]:
                    self.seen[w] = True
                    self.stack.append(w)
        return total

    # the graph, the stack and the marks change in the middle
    def exchange(self, after: int, other: Graph) -> int:
        seen = [False] * self.graph.n
        stack = [0]
        rounds = total = 0
        while stack:
            v = stack.pop()
            if seen[v]: continue
            seen[v] = True
            rounds += 1
            total = (total * 31 + v) % 1000003
            if rounds == after: self.graph = other
            if rounds == 2 * after: seen = [False] * (N + 5)
            if rounds == 3 * after: stack = stack[:len(stack) // 2] + [N - 1, 5]
            if rounds == 4 * after: stack.clear()
            for w in self.graph.adj[v]:
                if not seen[w]: stack.append(w)
        return total * 100 + rounds % 100

graph = Graph(N, 7)
s = Search(graph)
print(s.shortest(0, N - 1), s.shortest(0, 1), s.shortest(5, 40000))
print(s.reach(0), len(s.stack), all(s.seen))
for after in (1, 100, 3000, 15000): print(after, s.exchange(after, Graph(N, after)), s.graph is graph)

# numbers on the stack that are negative or too large: the error comes in the round that takes them
def follow(numbers: list[int], table: list[list[int]]) -> int:
    total = 0
    while numbers:
        i = numbers.pop()
        total += table[i][0] + len(table[i])
    return total
big = [[k, k + 1][:1 + k % 2] for k in range(N)]
print(follow([k * 7919 % N - N * (k % 2) for k in range(N)], big))
for wrong in (N, -N - 1, 1 << 62, -(1 << 62)):
    numbers = [k * 7919 % N for k in range(300)]
    numbers[150] = wrong
    try: print(follow(numbers, big))
    except IndexError as e: print(type(e).__name__, len(numbers))

# empty lists, a list that a round takes away, and two elements in a round
def pairs(numbers: list[int], table: list[list[int]]) -> int:
    total = 0
    while len(numbers) >= 2:
        a, b = numbers.pop(), numbers.pop()
        for x in table[a]: total += x
        table[b] = []
        if a % 5 == 0 and a + b > 100: numbers.append(a // 2)
    return total
print(pairs([k * 7919 % N for k in range(N)], big), sum(len(x) for x in big))

# keys of a table, texts among them; the stack is a parameter and a global variable
names = {f"node {k} of the tree": [f"node {2 * k + j} of the tree" for j in (1, 2) if 2 * k + j < 30000] for k in range(30000)}
todo = ["node 0 of the tree"]
def walk(stack: list[str]) -> int:
    count = 0
    while stack:
        name = stack.pop()
        count += len(name)
        for child in names[name]: stack.append(child)
    return count
print(walk(todo), len(todo))
todo += ["node 77 of the tree", "nobody"]
try: print(walk(todo))
except KeyError as e: print(e, len(todo))

# objects, None among them
class Node:
    def __init__(self, value: int):
        self.value = value
        self.left: Node | None = None
        self.right: Node | None = None
def make(depth: int, value: int) -> Node:
    n = Node(value)
    if depth > 0: n.left, n.right = make(depth - 1, 2 * value), make(depth - 1, 2 * value + 1)
    return n
def add(root: Node | None, weights: list[int]) -> int:
    stack, total = [root], 0
    while stack:
        n = stack.pop()
        if n is None: continue
        total += weights[n.value] * n.value
        stack.append(n.left)
        stack.append(n.right)
    return total
print(add(make(12, 1), [k % 3 for k in range(N * 2)]), add(None, []))
