# Loops that are called again and again with their two arrays exchanged: on NVIDIA's cards several rounds may run in one start (compiler/src/gpu/steps.rs, std/gpucuda.h).
# Whatever the card does, both arrays must hold what the processor gives, after any number of rounds, for any numbers in the cells, and whatever happens between
# the rounds. CYPRA_PTX_STEPS=off switches it off; both ways have to pass.
import gpu
import random

gpu._all(True)          # also the short loops, for which the processor would be chosen

type Field = gpu.Array2[u8]

random.seed(11)
def bits(h: int, w: int) -> list[list[u8]]: return [[u8(random.randint(0, 1)) for x in range(w)] for y in range(h)]
def bytes_(h: int, w: int, most: int = 255) -> list[list[u8]]: return [[u8(random.randint(0, most)) for x in range(w)] for y in range(h)]

# rounds of a step from this field; after each of these numbers of rounds both arrays are looked at
def play(step, field: list[list[u8]], counts: list[int]) -> list[list[u8]]:
    a = gpu.array(field)
    b = gpu.zeros((len(field), len(field[0])), u8)
    out: list[list[u8]] = []
    for n in counts:
        for k in range(n):
            step(a, b)
            a, b = b, a
        out.append(a.ravel())
        out.append(b.ravel())
    return out
def same(step, field: list[list[u8]], counts: list[int]):
    old = gpu.use(True)
    x = play(step, field, counts)
    gpu.use(False)
    y = play(step, field, counts)
    gpu.use(old)
    for i in range(len(x)):
        assert x[i] == y[i], f"{len(field)} x {len(field[0])}, look {i} of {counts}"

# ---------------------------------------------------------------- the rule applies

@gpu
def life(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        up, down = (y + h - 1) % h, (y + 1) % h
        for x in range(w):
            l, r = (x + w - 1) % w, (x + 1) % w
            n = int(old[up, l]) + int(old[up, x]) + int(old[up, r]) + int(old[y, l]) + int(old[y, r]) + int(old[down, l]) + int(old[down, x]) + int(old[down, r])
            new[y, x] = u8(1) if n == 3 or (n == 2 and old[y, x] == 1) else u8(0)
test "any number of rounds":
    same(life, bits(40, 64), [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 19, 20, 21, 30])
test "sizes at the limits":
    for h, w in [(9, 32), (10, 48), (3, 16), (8, 32), (33, 80), (64, 96), (31, 160), (100, 32), (1, 16), (2, 64), (65, 112)]: same(life, bits(h, w), [10, 1, 13])
test "sizes for which it runs round by round":
    for h, w in [(12, 45), (5, 7), (1, 1), (20, 40), (17, 33), (40, 8)]: same(life, bits(h, w), [10, 3])
test "any numbers in the cells at first":
    same(life, bytes_(40, 64), [1, 10, 5])
    same(life, bytes_(40, 64, 3), [12])
    one = bits(48, 64)
    one[17][33] = 255
    same(life, one, [11, 11])

@gpu
def life_loops(old: Field, new: Field):
    h, w = new.shape
    parallel for y in range(h):
        for x in range(w):
            n = 0
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    if dy == 0 and dx == 0: continue
                    n += int(old[(y + dy + h) % h, (x + dx + w) % w])
            if n == 3: new[y, x] = 1
            elif n == 2: new[y, x] = old[y, x]
            else: new[y, x] = 0
test "with loops over the neighbours": same(life_loops, bits(37, 96), [10, 7, 22])
test "a rule that keeps the number of a cell":
    same(life_loops, bytes_(24, 48), [3, 10])
    same(life_loops, bytes_(24, 48, 2), [11])

@gpu
def life_edges(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        up = y - 1 if y > 0 else h - 1
        down = y + 1
        if down == h: down = 0
        for x in range(w):
            l = w - 1 if x == 0 else x - 1
            r = x + 1 if x < w - 1 else 0
            n = u8(0)
            for v in [old[up, l], old[up, x], old[up, r], old[y, l], old[y, r], old[down, l], old[down, x], old[down, r]]: n += v & 1
            alive = old[y, x] != 0
            new[y, x] = u8(n == 3 or (alive and n == 2))
test "edges written with conditions": same(life_edges, bits(29, 64), [10, 9, 21])

# another neighbourhood, another rule: the majority of 13 cells, two rows and columns away
@gpu
def majority(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            n = 3 * int(old[y, x])
            for d in range(1, 3):
                n += int(old[(y + d) % h, x]) + int(old[(y + h - d) % h, x]) + int(old[y, (x + d) % w]) + int(old[y, (x - d + w) % w])
            n += int(old[(y + 1) % h, (x + 1) % w])
            new[y, x] = u8(1) if n > 6 else u8(0)
test "cells two away":
    same(majority, bits(32, 64), [10, 8, 17])
    same(majority, bits(7, 32), [9, 10])
    same(majority, bytes_(30, 48), [1, 8])

@gpu
def across(old: Field, new: Field):           # only the row itself, and shifts to one side
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            a, b, c = old[y, (x + w - 1) % w] & 1, old[y, x] & 1, old[y, (x + 1) % w] & 1
            new[y, x] = a ^ (b | c)
@gpu
def down_(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = old[(y + h - 1) % h, x] % 2
test "one dimension only":
    same(across, bits(5, 160), [10, 12])
    same(down_, bits(40, 48), [10, 12, 1])

# three kinds of cells: 0 resting, 1 firing, 2 tired
@gpu
def brain(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            n = 0
            for dy in range(-1, 2):
                for dx in range(-1, 2): n += 1 if old[(y + dy + h) % h, (x + dx + w) % w] == 1 else 0
            c = old[y, x]
            new[y, x] = u8(1) if c == 0 and n == 2 else u8(2) if c == 1 else u8(0)
test "numbers up to 3":
    same(brain, bytes_(40, 64, 2), [10, 11, 30])
    same(brain, bytes_(40, 64), [4, 10])

@gpu
def flags(old: gpu.Array2[bool], new: gpu.Array2[bool]):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = old[(y + 1) % h, x] != (old[y, (x + 1) % w] and not old[(y + h - 1) % h, (x + w - 1) % w])
def run_flags():
    a, b = gpu.array([[(x * x + y * 3) % 5 < 2 for x in range(48)] for y in range(21)]), gpu.zeros((21, 48), bool)
    for k in range(14):
        flags(a, b)
        a, b = b, a
    return a.ravel() + b.ravel()
def both(f):
    old = gpu.use(True)
    x = f()
    gpu.use(False)
    y = f()
    gpu.use(old)
    assert x == y
test "cells that are True or False": both(run_flags)

@gpu
def squared(old: Field, new: Field, n: int):  # one name for both sizes
    parallel for y in range(n):
        for x in range(n):
            new[y, x] = u8(1) if int(old[(y + 1) % n, x]) + int(old[y, (x + 1) % n]) + int(old[(y + n - 1) % n, (x + n - 1) % n]) == 1 else u8(0)
def run_squared():
    a, b = gpu.array(bits_of(48, 48)), gpu.zeros((48, 48), u8)
    for k in range(5):
        squared(a, b, 48)
        squared(b, a, 48)
    # only a corner: then it is not all of the array
    for k in range(5):
        squared(a, b, 32)
        squared(b, a, 32)
    return a.ravel() + b.ravel()
def bits_of(h: int, w: int): return [[u8((x * 7 + y * y * 3 + x * y) % 5 < 2) for x in range(w)] for y in range(h)]
test "a corner of the arrays": both(run_squared)

@gpu
def sleepy(old: Field, new: Field):           # with a loop of its own, whose first start is timed; and it only gives small numbers when it reads small ones
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            n = 0
            for d in range(1, 4): n += int(old[(y + d) % h, x]) + int(old[y, (x + d) % w])
            new[y, x] = old[(y + h - 1) % h, x] if n % 2 == 0 else u8(1)
def run_sleepy() -> list[u8]:
    a, b = gpu.array(bits_of(40, 64)), gpu.zeros((40, 64), u8)
    for k in range(20):
        sleepy(a, b)
        a, b = b, a
    return a.ravel() + b.ravel()
test "one long list from the first start on": both(run_sleepy)

# ---------------------------------------------------------------- what happens between the rounds

@gpu
def invert(a: Field):
    h, w = a.shape
    parallel for y in range(h):
        for x in range(w): a[y, x] = 1 - (a[y, x] & 1)
@gpu
def add_up(a: Field, sums: gpu.Array[int]):
    h, w = a.shape
    parallel for y in range(h):
        n = 0
        for x in range(w): n += int(a[y, x])
        sums[y] += n
def between() -> list[int]:
    a, b = gpu.array(bits_of(33, 64)), gpu.zeros((33, 64), u8)
    sums, out = gpu.zeros(33, int), [0] * 0
    def rounds(n: int):
        for k in range(n):
            life(a, b)
            life(b, a)
    rounds(3)
    add_up(b, sums)                     # another loop reads the array of the round before the last
    rounds(2)
    out += [int(a[3, 5]), int(b[3, 5])]  # the processor reads
    rounds(6)
    a[7, 9] = 1 - a[7, 9]               # ... and writes
    rounds(2)
    b[0, 0] = 200                       # a number that is not small any more, in the array that is written next: nobody ever sees it
    rounds(5)
    a[0, 0] = 200                       # in the one that is read next
    rounds(5)
    invert(a)
    life(a, b)
    life(a, b)                          # twice the same, not exchanged
    life(b, a)
    c = a.copy()
    rounds(1)
    life(b, c)                          # a third array
    life(c, a)
    life(a, b)
    a.fill(1)
    life(a, b)
    rounds(5)
    add_up(a, sums)
    return out + sums.tolist() + [int(v) for v in a.ravel()] + [int(v) for v in b.ravel()] + [int(v) for v in c.ravel()]
test "other work between the rounds": both(between)

def three() -> list[u8]:
    v = [gpu.array(bits_of(40, 32)), gpu.zeros((40, 32), u8), gpu.zeros((40, 32), u8)]
    for k in range(20): life(v[k % 3], v[(k + 1) % 3])
    return v[0].ravel() + v[1].ravel() + v[2].ravel()
test "three arrays in a ring": both(three)

def two_fields() -> list[u8]:
    a, b = gpu.array(bits_of(40, 32)), gpu.zeros((40, 32), u8)
    c, d = gpu.array(bits_of(40, 32)), gpu.zeros((40, 32), u8)
    for k in range(6):
        life(a, b)
        life(b, a)
        brain(c, d)
        brain(d, c)
    for k in range(12):
        life(a, b)
        a, b = b, a
        if k == 5: gpu.sync()
    return a.ravel() + b.ravel() + c.ravel() + d.ravel()
test "two fields in turn": both(two_fields)

def lost_arrays() -> list[u8]:
    out: list[u8] = []
    for i in range(6):
        a, b = gpu.array(bits_of(24 + i, 64)), gpu.zeros((24 + i, 64), u8)
        for k in range(4 + i):
            life(a, b)
            a, b = b, a
        if i % 2 == 0: out += a.ravel()     # the others are never looked at
    return out
test "arrays that nobody needs any more": both(lost_arrays)

one_a, one_b = gpu.array(bits_of(40, 64)), gpu.zeros((40, 64), u8)
def look_a() -> int: return sum([int(one_a[y, x]) << (x + y) % 13 for y in range(40) for x in range(64)])
def look_b() -> int: return sum([int(one_b[y, x]) << (x + y) % 13 for y in range(40) for x in range(64)])
def other_thread() -> list[int]:             # the main thread has not waited: the other one must see all rounds (with OpenGL it has to wait, as always)
    out: list[int] = []
    one_a.set([u8((i * i + i // 7) % 5 < 2) for i in range(40 * 64)])
    for i in range(3):
        for k in range(6 + i):
            life(one_a, one_b)
            life(one_b, one_a)
        if not gpu._teams(): gpu.sync()
        t = spawn look_a()
        out.append(t.join())
        life(one_a, one_b)
        if not gpu._teams(): gpu.sync()
        t = spawn look_b()
        out.append(t.join())
    gpu.sync()
    return out
test "another thread reads": both(other_thread)

# ---------------------------------------------------------------- the rule must not apply

@gpu
def inside(old: Field, new: Field):           # the border stays as it is in each of the two arrays
    h, w = old.shape
    parallel for y in range(1, h - 1):
        for x in range(1, w - 1):
            new[y, x] = u8(1) if int(old[y - 1, x]) + int(old[y + 1, x]) + int(old[y, x - 1]) + int(old[y, x + 1]) == 2 else u8(0)
test "a border that nobody writes": same(inside, bits(40, 64), [10, 11])

@gpu
def smooth(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = u8((int(old[y, (x + 1) % w]) + int(old[(y + 1) % h, x]) + 2 * int(old[y, x])) // 4)
test "numbers that are not small": same(smooth, bytes_(40, 64), [10, 3])

@gpu
def sometimes(old: Field, new: Field):        # a cell that stays what it was two rounds ago
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            if old[y, (x + 1) % w] == 1: new[y, x] = 1 - (old[(y + 1) % h, x] & 1)
test "cells that are not always written": same(sometimes, bits(40, 64), [10, 11])

@gpu
def by_place(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = u8(1) if (x + y) % 3 == 0 and old[y, x] == 0 else old[(y + 1) % h, x] & 1
test "a rule that depends on the place": same(by_place, bits(40, 64), [10, 11])

@gpu
def turned(old: Field, new: Field):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = 1 - (old[x % h, y % w] & 1)
test "rows and columns exchanged": same(turned, bits(64, 64), [10, 11])

@gpu
def limit(old: Field, new: Field, k: int):    # another number from outside in every round
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = u8(1) if int(old[y, x]) + int(old[(y + 1) % h, x]) + int(old[y, (x + 1) % w]) == k else u8(0)
def limits() -> list[u8]:
    a, b = gpu.array(bits_of(33, 64)), gpu.zeros((33, 64), u8)
    for k in range(12):
        limit(a, b, k % 2 + 1)
        a, b = b, a
    return a.ravel() + b.ravel()
test "another number in every round": both(limits)

@gpu
def crowded(old: Field, new: Field):          # an error for large numbers only
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w):
            n = old[y, (x + 1) % w] + old[(y + 1) % h, x] + old[y, x]
            new[y, x] = u8(1) if n == 1 else u8(0)
test "an error that only some numbers make":
    same(crowded, bits(40, 64), [10, 11])
    a, b = gpu.array(bits_of(40, 64)), gpu.zeros((40, 64), u8)
    for k in range(4):
        crowded(a, b)
        crowded(b, a)
    a[20, 20] = 255
    a[20, 21] = 255
    hit = False
    try:
        for k in range(6):
            crowded(a, b)
            crowded(b, a)
        gpu.sync()
    except OverflowError: hit = True
    assert hit
    gpu.sync()

@gpu
def outside(old: Field, new: Field, d: int):
    h, w = old.shape
    parallel for y in range(h):
        for x in range(w): new[y, x] = u8(1) if old[(y + 1) % h, x + d] == 0 else u8(0)
test "a wrong index is still found":
    a, b = gpu.array(bits_of(16, 32)), gpu.zeros((16, 32), u8)
    for k in range(3):
        outside(a, b, 0)
        outside(b, a, 0)
    hit = False
    try:
        outside(a, b, 1)
        gpu.sync()
    except IndexError: hit = True
    assert hit
