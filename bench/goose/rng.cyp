# xorshift64: the same numbers as rng.goose, bench.h and bench.rs, so that every language works on the same input
@inline
def xs_next(x: u64) -> u64:
    x ^= x << 13
    x ^= x >> 7
    x ^= x << 17
    return x

@inline
def xs_mod(x: u64, k: int) -> int: return int(x % u64(k))
