# arena of 12-byte structs, u32 links
from rng import xs_next, xs_mod

DEPTH = 20                               # BENCH_N
PASSES = 8
M: u64 = 1000003                         # keeps every value in range: +% and *% never wrap

NUM: u8 = 0
ADD: u8 = 1
MUL: u8 = 2
NEG: u8 = 3

struct Node:
    kind: u8
    a: u32                               # a number or the place of the (first) operand
    b: u32

@inline
def push(pool: list[Node], kind: u8, a: int, b: int = 0) -> int:
    pool.append(Node(kind, u32(a), u32(b)))
    return len(pool) - 1

def build(pool: list[Node], depth: int, seed: u64) -> int:
    s = xs_next(seed)
    if depth == 0: return push(pool, NUM, xs_mod(s, 1000))
    k = xs_mod(s, 8)
    if k < 1: return push(pool, NEG, build(pool, depth - 1, s))
    a = build(pool, depth - 1, s)
    b = build(pool, depth - 1, xs_next(s))
    return push(pool, ADD if k < 5 else MUL, a, b)

# The pass number enters at the leaves, so that the eight evaluations are eight different computations.
def eval(pool: list[Node], i: u32, p: u64) -> u64:
    n = pool[i]
    if n.kind == NUM: return (u64(n.a) +% p) % M
    a = eval(pool, n.a, p)
    if n.kind == NEG: return (M -% a) % M
    b = eval(pool, n.b, p)
    return (a +% b if n.kind == ADD else a *% b) % M

def main():
    pool: list[Node] = []
    root = build(pool, DEPTH, 12345)
    total: u64 = 0
    for p in range(PASSES): total = (total +% eval(pool, u32(root), u64(p))) % M
    print(len(pool))
    print(total)
