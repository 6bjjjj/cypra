def power(x, n):
    if n == 0:
        return 1
    return x * power(x, n - 1)
print(power(2, 5), power(2.0, 3))
def total(xs):
    if not xs:
        return 0
    return xs[0] + total(xs[1:])
print(total([1, 2, 3]), total([0.5, 0.25]))
def flatten(t):
    if t is None:
        return []
    return flatten(t[0]) + [t[1]] + flatten(t[2])
def search(node, v):
    if node is None:
        return None
    if node.v == v:
        return node
    if v < node.v:
        return search(node.left, v)
    return search(node.right, v)
class Node:
    def __init__(self, v):
        self.v = v
        self.left = None
        self.right = None
    def insert(self, v):
        if v < self.v:
            if self.left is None:
                self.left = Node(v)
            else:
                self.left.insert(v)
        elif self.right is None:
            self.right = Node(v)
        else:
            self.right.insert(v)
    def height(self):
        l = self.left.height() if self.left else 0
        r = self.right.height() if self.right else 0
        return 1 + max(l, r)
    def __iter__(self):
        if self.left:
            yield from self.left
        yield self.v
        if self.right:
            yield from self.right
root = Node(5)
for x in [3, 8, 1, 4, 9]:
    root.insert(x)
print(list(root), root.height(), search(root, 4) is not None, search(root, 7))
def collatz(n, steps=0):
    if n == 1:
        return steps
    return collatz(n // 2 if n % 2 == 0 else 3 * n + 1, steps + 1)
print(collatz(27))
def ack(m, n):
    if m == 0:
        return n + 1
    if n == 0:
        return ack(m - 1, 1)
    return ack(m - 1, ack(m, n - 1))
print(ack(2, 3))
def avg(xs):
    if len(xs) == 1:
        return xs[0]
    h = len(xs) // 2
    return (avg(xs[:h]) * h + avg(xs[h:]) * (len(xs) - h)) / len(xs)
print(avg([1, 2, 3, 4]))
def nested(d, path):
    if not path:
        return "leaf"
    return nested(d, path[1:]) + "." + path[0]
print(nested({}, ["a", "b"]))
def is_even(n):
    return True if n == 0 else is_odd(n - 1)
def is_odd(n):
    return False if n == 0 else is_even(n - 1)
print(is_even(10), is_odd(10))
def outer(n):
    def f(k):
        return 0 if k <= 0 else g(k - 1) + 1
    def g(k):
        return 0 if k <= 0 else f(k - 2) + 10
    return f(n)
print(outer(9))
