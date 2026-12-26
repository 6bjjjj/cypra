# A constant of the module is next to a number of a sized type what the literal would be there
IM = 139968
IA, SMALL = 3877, 3
LOW = -5
BIG = 5000000000
WIDE: int = 7
def next(seed: u32) -> u32: return (seed * 3877 + 29573) % IM
def far(x: u32) -> bool: return x < BIG
seed: u32 = 42
seed = (seed * 3877 + 29573) % IM
print(seed, next(seed), seed < IM, IM > seed, far(seed))
b: u8 = 250
print(b +% SMALL if False else b, IM + 1, IM / 2)
k: i32 = 7
k = k * LOW
print(k, k + WIDE, "abcd"[u64(2)], "abcd"[u8(1)])
def local() -> u32:
    IM = 10            # a variable of its own
    s: u32 = 9
    return s + u32(IM)
print(local())
