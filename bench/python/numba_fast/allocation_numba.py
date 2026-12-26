# Many small objects, written for Numba: trees, words in a dictionary, lists of lists.
# Objects, strings and lists of Numba itself are slow (each one is a counted block of memory), so the data
# lives in NumPy arrays: a node, a word or a row is a place in a big array, taken by moving an index.
# The number of nodes, words and rows that are made, filled and visited is that of the original.
import time

import numpy as np
from numba import njit

fast = njit(error_model="numpy", boundscheck=False)
# forceinline and not inline="always": the same speed, but compiled in 2 seconds instead of 20
inlined = njit(error_model="numpy", boundscheck=False, forceinline=True)

# ---- trees: 440 ms with a jitclass, 77 ms with a pool and plain recursion

@inlined
def build0(left, right, at):
    left[at] = -1
    right[at] = -1
    return at + 1

def one_level_more(below):
    @inlined
    def build(left, right, at):
        middle = below(left, right, at)
        node = below(left, right, middle)
        left[node] = middle - 1
        right[node] = node - 1
        return node + 1
    return build

# The lowest levels are copied into their caller, because a recursive call of Numba is dear
build1 = one_level_more(build0)
build2 = one_level_more(build1)
build3 = one_level_more(build2)
build4 = one_level_more(build3)
build5 = one_level_more(build4)
build6 = one_level_more(build5)

@fast
def build(left, right, at, depth):
    # Makes a tree from place `at` on, children first; its root is the last node, one before the result
    if depth == 6: return build6(left, right, at)
    if depth == 5: return build5(left, right, at)
    if depth == 4: return build4(left, right, at)
    if depth == 3: return build3(left, right, at)
    if depth == 2: return build2(left, right, at)
    if depth == 1: return build1(left, right, at)
    if depth == 0: return build0(left, right, at)
    middle = build(left, right, at, depth - 1)
    node = build(left, right, middle, depth - 1)
    left[node] = middle - 1
    right[node] = node - 1
    return node + 1

@fast
def count(left, right, waiting, node):
    # Follows every link; a small stack of right children instead of recursion (5 times faster)
    r = 0
    top = 0
    while True:
        while node >= 0:
            r += 1
            other = right[node]
            node = left[node]
            if other >= 0:
                if left[other] < 0 and right[other] < 0:
                    r += 1          # a leaf need not go through the stack
                else:
                    waiting[top] = other
                    top += 1
        if top == 0:
            return r
        top -= 1
        node = waiting[top]

@fast
def trees(deepest):
    left = np.empty(2 << deepest, np.int32)
    right = np.empty(2 << deepest, np.int32)
    waiting = np.empty(64, np.int32)
    total = 0
    for depth in range(4, deepest + 1, 2):
        for _ in range(1 << (deepest - depth)):
            # every tree starts at place 0 again: that forgets the tree before
            total += count(left, right, waiting, build(left, right, 0, depth) - 1)
    return total

# ---- words: 1280 ms with typed.Dict and str, 226 ms with typed.Dict and the 8 byte words from below,
# ---- 77 ms with words of any length as bytes in one array
# A word has at most 7 letters, so its text fits in the 8 bytes of one integer (what NumPy calls "S8").
# Such words are compared and hashed in one step.

u32, u64 = np.uint32, np.uint64
FACTOR = u64(0x9E3779B97F4A7C15)

@fast
def make_words(first, number, value, word):
    # A block of words at a time and no loop over the digits: the second loop becomes SIMD code
    for i in range(number):
        value[i] = u64(first + i) * u64(7919) % u64(100003)
    for i in range(number):
        v = value[i]
        a = v // u32(10)
        b = v // u32(100)
        c = v // u32(1000)
        d = v // u32(10000)
        e = v // u32(100000)
        w = u64(v - a * u32(10))
        w = (w << u64(8)) | u64(a - b * u32(10))
        w = (w << u64(8)) | u64(b - c * u32(10))
        w = (w << u64(8)) | u64(c - d * u32(10))
        w = (w << u64(8)) | u64(d - e * u32(10))
        w = (w << u64(8)) | u64(e)
        zeros = u64(a == 0) + u64(b == 0) + u64(c == 0) + u64(d == 0) + u64(e == 0)
        w = (w + u64(0x303030303030)) >> (u64(8) * zeros)    # digits to letters, without leading zeros
        word[i] = (w << u64(8)) | u64(119)                   # "w" in front

@fast
def add_words(word, i, number, keys, counts, shift, used):
    # Counts words until the block is done or the table is a third full.
    # A function of its own: here the arrays never change, which gives a much faster loop.
    mask = keys.size - 1
    while i < number:
        w = word[i]
        j = np.int64((w * FACTOR) >> shift)
        while keys[j] != w:
            if keys[j] == 0:
                if used * 3 >= keys.size:
                    return i, used
                keys[j] = w
                used += 1
                break
            j = (j + 1) & mask
        counts[j] += 1
        i += 1
    return i, used

@fast
def grow(keys, counts, bits):
    new_keys = np.zeros(1 << bits, np.uint64)
    new_counts = np.zeros(1 << bits, np.int32)
    mask = new_keys.size - 1
    for i in range(keys.size):
        if keys[i] != 0:
            j = np.int64((keys[i] * FACTOR) >> u64(64 - bits))
            while new_keys[j] != 0:
                j = (j + 1) & mask
            new_keys[j] = keys[i]
            new_counts[j] = counts[i]
    return new_keys, new_counts

@fast
def words(n):
    # The table starts small and grows, as the dictionary of Python does
    block = 1000
    value = np.empty(block, np.uint32)
    word = np.empty(block, np.uint64)
    bits = 3
    keys = np.zeros(1 << bits, np.uint64)
    counts = np.zeros(1 << bits, np.int32)
    used = 0
    for first in range(0, n, block):
        number = min(block, n - first)
        make_words(first, number, value, word)
        i = 0
        while True:
            i, used = add_words(word, i, number, keys, counts, u64(64 - bits), used)
            if i == number:
                break
            bits += 1
            keys, counts = grow(keys, counts, bits)
    return used, counts.max()

# ---- lists: 330 ms with lists of lists, 140 ms with a list of arrays

@fast
def lists(steps, n):
    # All rows of one step lie one after the other in one array; a row is its start and its size
    numbers = np.empty(n * 50 + 8, np.int64)
    start = np.empty(n, np.int64)
    size = np.empty(n, np.int64)
    total = 0
    for k in range(steps):
        at = 0
        for i in range(n):
            m = i % 50
            start[i] = at
            size[i] = m
            # Whole eights are written, so that no slow rest of a SIMD loop is left;
            # what is too much lies behind the row and is covered by the next one
            for j in range((m + 7) & -8):
                numbers[at + j] = j * k
            at += m
        for i in range(n):
            total += size[i]
        total += numbers[start[49] + 3]
    return total

def main():
    t = time.perf_counter()
    trees(4)
    words(100)
    lists(1, 50)
    compile_time = time.perf_counter() - t

    # perf_counter: time.time() moves in steps of about 15 ms on Windows with Python 3.12
    t = time.perf_counter()
    total = trees(18)
    print("trees", time.perf_counter() - t, "check", total)
    t = time.perf_counter()
    different, most = words(1500000)
    print("words", time.perf_counter() - t, "check", different, most)
    t = time.perf_counter()
    total = lists(60, 20000)
    print("lists", time.perf_counter() - t, "check", total)
    print("compile", compile_time)

main()
