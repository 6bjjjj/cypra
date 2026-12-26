# A field whose list nobody else ever has: a large one goes back as soon as the field gets another list (runtime/gc.c, cy_give_back)
class Node:
    def __init__(self, item, left=None, right=None):
        self.item = item
        self.left = left
        self.right = right

class Store:
    def __init__(self):
        self.numbers = []
        self.nodes = []
        self.words = []

    def fill(self, n, k):
        self.numbers = []
        self.nodes = []
        for i in range(n):
            self.numbers.append(i * k)
            self.nodes.append(Node(i + k))
        self.words = [str(i * k) + " and a text that is longer than the others" for i in range(n // 10)]

    def link(self):
        for i in range(1, len(self.nodes)):
            p = self.nodes[(i - 1) // 2]
            if i % 2: p.left = self.nodes[i]
            else: p.right = self.nodes[i]
        return self.nodes[0]

    def keep_even(self):
        self.numbers = [x for x in self.numbers if x % 2 == 0]
        self.words = [w[2:] for w in self.words]
        self.nodes = self.nodes[:len(self.nodes) // 2]

    def total(self):
        return sum(self.numbers) + sum(len(w) for w in self.words) + sum(x.item for x in self.nodes)

def add_up(node):
    n = node.item
    if node.left: n += add_up(node.left)
    if node.right: n += add_up(node.right)
    return n

store = Store()
other = Store()
kept = []
for k in range(1, 9):
    store.fill(20000 * k % 70001 + 5, k)
    other.fill(30000, k + 1)
    root = store.link()
    print(k, len(store.numbers), store.total(), add_up(root))
    store.keep_even()
    kept.append(root)
    print(k, len(store.numbers), len(store.nodes), store.total(), add_up(root), store.words[-1], other.total())
    store.numbers = [k]
    store.nodes = []
    print(store.numbers, len(store.nodes), store.words[0])
print([add_up(x) for x in kept])
