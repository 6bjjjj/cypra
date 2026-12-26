# A value that may be None, though the program never wrote its type: it is used as in Python, and None raises what Python raises
class Node:
    def __init__(self, v, left=None, right=None):
        self.v = v
        self.left = left
        self.right = right
    def twice(self): return self.v * 2

def tree(d): return Node(d, tree(d - 1), tree(d - 1)) if d > 0 else Node(0)
def total(n):
    l, r = n.left, n.right
    if l is None: return n.v
    return n.v + total(l) + total(r)

def tries(f):
    try: print("ok", f())
    except AttributeError as e: print("AttributeError:", e)
    except TypeError as e: print("TypeError:", e)

def find(xs, k):
    for x in xs:
        if x.v == k: return x

def main():
    print(total(tree(4)))
    points = [None] * 5
    for i in range(5): points[i] = Node(i)
    for p in points: p.v += 1
    print([p.twice() for p in points], sum(p.v for p in points))
    best = None
    for x in [3, 9, 4]:
        if best is None or x > best: best = x
    print(best + 1, -best, best < 10, 10 - best)
    words = None
    for k in range(2): words = ["a", "b", str(k)]
    print([w for w in words], len(words), words[2], "a" in words)
    for a, b in zip(words, points): print(a, b.v)
    leaf = Node(1)
    tries(lambda: leaf.left.v)
    tries(lambda: leaf.left.twice())
    tries(lambda: leaf.left.left.v)
    tries(lambda: find(points, 3).v)
    tries(lambda: find(points, 77).v)
    hole = [None] * 3
    hole[1] = 5
    tries(lambda: hole[1] + 1)
    tries(lambda: hole[0] + 1)
    tries(lambda: 1 + hole[0])
    tries(lambda: hole[0] < 3)
    tries(lambda: 3 >= hole[2])
    tries(lambda: -hole[0])
    rows = [None] * 2
    rows[0] = [1, 2, 3]
    tries(lambda: rows[0][1])
    tries(lambda: rows[1][1])
    tries(lambda: sum(x for x in rows[1]))
    tries(lambda: 2 in rows[0])
    tries(lambda: 2 in rows[1])

main()
