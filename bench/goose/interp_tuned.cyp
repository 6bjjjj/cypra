# words: leaf 4 bytes, branch 8, u32 links
from rng import xs_next, xs_mod

DEPTH = 20                               # BENCH_N
PASSES = 8
M: u64 = 1000003                         # keeps every value in range: +% and *% never wrap

# The low two bits of the first word of a node are its kind, the others are a number or the place of the (first) operand.
# Add and Mul have a second word, the place of the second operand.
NUM = 0
ADD = 1
MUL = 2
NEG = 3

count = 0

@inline
def push(pool: list[u32], word: int) -> int:
    pool.append(u32(word))
    return len(pool) - 1

def build(pool: list[u32], depth: int, seed: u64) -> int:
    global count
    count += 1
    s = xs_next(seed)
    if depth == 0: return push(pool, xs_mod(s, 1000) << 2 | NUM)
    k = xs_mod(s, 8)
    if k < 1: return push(pool, build(pool, depth - 1, s) << 2 | NEG)
    a = build(pool, depth - 1, s)
    b = build(pool, depth - 1, xs_next(s))
    i = push(pool, a << 2 | (ADD if k < 5 else MUL))
    pool.append(u32(b))
    return i

# The pass number enters at the leaves, so that the eight evaluations are eight different computations.
def eval(pool: list[u32], i: int, p: u64) -> u64:
    word = int(pool[i])
    kind, x = word & 3, word >> 2
    if kind == NUM: return (u64(x) +% p) % M
    a = eval(pool, x, p)
    if kind == NEG: return (M -% a) % M
    b = eval(pool, int(pool[i + 1]), p)
    return (a +% b if kind == ADD else a *% b) % M

def main():
    pool: list[u32] = []
    pool.reserve(3 << DEPTH)             # enough for a full tree; what is never written takes no memory
    root = build(pool, DEPTH, 12345)
    total: u64 = 0
    for p in range(PASSES): total = (total +% eval(pool, root, u64(p))) % M
    print(count)
    print(total)
