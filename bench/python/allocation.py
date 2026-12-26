# Many small objects: trees that are built, visited and forgotten; words in a dictionary; lists of lists
from __future__ import annotations
import time
from typing import Optional

class Node:
    left: Optional[Node]
    right: Optional[Node]
    def __init__(self, left: Optional[Node], right: Optional[Node]):
        self.left = left
        self.right = right

def build(depth: int) -> Node:
    if depth == 0: return Node(None, None)
    return Node(build(depth - 1), build(depth - 1))

def count(n: Node) -> int:
    r = 1
    if n.left is not None: r += count(n.left)
    if n.right is not None: r += count(n.right)
    return r

def main():
    t = time.time()
    total = 0
    for depth in range(4, 19, 2):
        for _ in range(1 << (18 - depth)): total += count(build(depth))
    print("trees", time.time() - t, "check", total)
    t = time.time()
    words = {}
    for i in range(1500000):
        w = "w" + str(i * 7919 % 100003)
        words[w] = words.get(w, 0) + 1
    print("words", time.time() - t, "check", len(words), max(words.values()))
    t = time.time()
    total = 0
    for k in range(60):
        rows = [[j * k for j in range(i % 50)] for i in range(20000)]
        total += sum([len(r) for r in rows]) + rows[49][3]
    print("lists", time.time() - t, "check", total)

main()
