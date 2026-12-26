# Many small objects: the program of bench/python with as few changes as Numba needs: jitclass for the nodes of the trees, Numba's own strings, dictionary and lists
import time
import numpy as np
from numba import deferred_type, int64, njit, optional, types
from numba.experimental import jitclass
from numba.typed import Dict

node_type = deferred_type()

@jitclass([("left", optional(node_type)), ("right", optional(node_type))])
class Node:
    def __init__(self, left, right):
        self.left = left
        self.right = right

node_type.define(Node.class_type.instance_type)

@njit(Node.class_type.instance_type(int64))
def build(depth):
    if depth == 0: return Node(None, None)
    return Node(build(depth - 1), build(depth - 1))

@njit(int64(Node.class_type.instance_type))
def count(n):
    r = 1
    if n.left is not None: r += count(n.left)
    if n.right is not None: r += count(n.right)
    return r

@njit
def trees(first, last):
    total = 0
    for depth in range(first, last, 2):
        for _ in range(1 << (18 - depth)): total += count(build(depth))
    return total

@njit
def words(n):
    words = Dict.empty(key_type=types.unicode_type, value_type=types.int64)
    for i in range(n):
        w = "w" + str(i * 7919 % 100003)
        words[w] = words.get(w, 0) + 1
    most = 0
    for v in words.values(): most = max(most, v)
    return len(words), most

@njit
def lists(steps, n):
    total = 0
    for k in range(steps):
        rows = [[j * k for j in range(i % 50)] for i in range(n)]
        for r in rows: total += len(r)
        total += rows[49][3]
    return total

def main():
    t = time.perf_counter(); trees(18, 19); words(10); lists(1, 50); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    total = trees(4, 19)
    print("trees", time.perf_counter() - t, "check", total)
    t = time.perf_counter()
    n, most = words(1500000)
    print("words", time.perf_counter() - t, "check", n, most)
    t = time.perf_counter()
    total = lists(60, 20000)
    print("lists", time.perf_counter() - t, "check", total)

main()
