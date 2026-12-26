# Nodes that lead to newer ones: caches that forget the oldest, queues, trees, lists in enums. The loops around them clear the stack after a collection
# (effects/regions.rs, Sweeps); what is still in use has to survive that, also in the frames of callers, generators, closures and exceptions.
class Node:
    def __init__(self, key, value):
        self.key = key
        self.value = value
        self.prev: Node | None = None
        self.next: Node | None = None

class Cache:
    def __init__(self, capacity):
        self.capacity = capacity
        self.nodes: dict[str, Node] = {}
        self.head: Node | None = None
        self.tail: Node | None = None

    def front(self, n):
        n.prev, n.next = None, self.head
        if self.head: self.head.prev = n
        self.head = n
        if self.tail is None: self.tail = n

    def unlink(self, n):
        if n.prev: n.prev.next = n.next
        else: self.head = n.next
        if n.next: n.next.prev = n.prev
        else: self.tail = n.prev

    def get(self, key):
        n = self.nodes.get(key)
        if n is None: return None
        self.unlink(n)
        self.front(n)
        return n.value

    def put(self, key, value):
        n = self.nodes.get(key)
        if n is not None:
            n.value = value
            self.unlink(n)
            self.front(n)
            return None
        gone = None
        if len(self.nodes) >= self.capacity:
            old = self.tail
            self.unlink(old)
            del self.nodes[old.key]
            gone = old.value
        n = Node(key, value)
        self.nodes[key] = n
        self.front(n)
        return gone

def simulate(rounds):
    cache, seed, hits, gone = Cache(300), 42, 0, 0
    for i in range(rounds):
        seed = (seed * 3877 + 29573) % 139968
        key = f"a longer key than fits into fifteen bytes {seed % 1000}"
        if cache.get(key) is not None: hits += 1
        else:
            old = cache.put(key, [i, seed])
            if old is not None: gone = (gone * 31 + old[0]) % 1000003
    n, order = cache.head, 0
    while n:
        order = (order * 7 + n.value[1]) % 1000003
        n = n.next
    return hits, gone, order, len(cache.nodes)

class Tree:
    def __init__(self, key, parent=None):
        self.key = key
        self.parent: Tree | None = parent
        self.kids: list[Tree] = []

def grow(depth, width, parent=None, key=1):
    t = Tree(key, parent)
    if depth:
        for k in range(width): t.kids.append(grow(depth - 1, width, t, key * width + k))
    return t

def walk(t):
    yield t.key
    for k in t.kids:
        yield from walk(k)

def total(t): return t.key + sum(total(k) for k in t.kids)

def held(rounds):                # what the caller's frame holds while the loop inside makes and forgets nodes
    first = Node("first", [1, 2, 3])
    last = first
    makers = []
    for i in range(rounds):
        n = Node(str(i), [i] * 3)
        n.prev = last
        last = n
        if i % 50 == 0:
            makers.append(lambda keep=n: keep.value[0])
            last.prev = None     # the chain before it is free
        try:
            if i % 97 == 0: raise ValueError(n.key)
        except ValueError as e:
            first.value.append(int(str(e)))
    return first.key, len(first.value), sum(first.value), sum(f() for f in makers), last.value

def queue(rounds):
    head: Node | None = Node("0", [0])
    tail = head
    total = 0
    for i in range(1, rounds):
        n = Node(str(i), [i])
        tail.next = n
        tail = n
        if i % 3 == 0 and head:
            total += head.value[0]
            head = head.next
    while head:
        total = total * 3 % 1000003 + head.value[0]
        head = head.next
    return total

print(simulate(20000))
t = grow(5, 5)
above = t.kids[3].kids[2].parent
print(total(t), sum(walk(t)), above.key if above is not None else -1)
print(sum(total(grow(3, 4)) for _ in range(60)))
print(held(5000))
print(queue(20000))
g = walk(t)
first = [next(g) for _ in range(10)]
for r in range(20): simulate(200)
print(first, sum(g))
