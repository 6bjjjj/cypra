# a permutation in a u64, two at once
import sys

# Element i of a permutation is digit i (4 bits) of a number, stored as 15 - element. Next to it goes the same number with its digits in opposite
# order: reversing the first elements then means to take the digits from there. With s = 4 * (15 - element in front) that needs two shifts,
# and s == 60 says that 0 is in front, when a reversal changes nothing any more.
ONES: u64 = 0xFFFFFFFFFFFFFFFF

@inline
def digits_reversed(x: u64) -> u64:
    x = x >> 4 & 0x0F0F0F0F0F0F0F0F | (x & 0x0F0F0F0F0F0F0F0F) << 4
    x = x >> 8 & 0x00FF00FF00FF00FF | (x & 0x00FF00FF00FF00FF) << 8
    x = x >> 16 & 0x0000FFFF0000FFFF | (x & 0x0000FFFF0000FFFF) << 16
    return x >> 32 | x << 32

# How often can a and b be reversed? Both at once keep the processor busy, and only one jump for both cannot be foreseen.
@inline
def flips(a: u64, b: u64) -> (int, int):
    back_a, back_b = digits_reversed(a), digits_reversed(b)
    s, t = (a & 15) << 2, (b & 15) << 2
    na, nb = 0, 0
    while s & t != 60:
        na += int(s != 60)
        nb += int(t != 60)
        front = back_a >> s
        back_a = back_a & ~(ONES << s) | a << s
        a = a & ~(ONES >> s) | front
        s = (front & 15) << 2
        front = back_b >> t
        back_b = back_b & ~(ONES << t) | b << t
        b = b & ~(ONES >> t) | front
        t = (front & 15) << 2
    return (na, nb)

# The next permutation in the prescribed order: the first r + 1 elements move one place, for the first r whose turn is not over
@inline
def next_permutation(p: u64, count: list[int]) -> u64:
    p = p & ~u64(255) | (p & 15) << 4 | p >> 4 & 15
    r = 1
    while r < 15:
        count[r] += 1
        if count[r] <= r: break
        count[r] = 0
        r += 1
        moved = (u64(16) << 4 * r) -% 1  # the digits 0 .. r
        p = p & ~moved | p >> 4 & moved >> 4 | (p & 15) << 4 * r
    return p

def factorial(n: int) -> int: return 1 if n < 2 else n * factorial(n - 1)

# The permutation number `at` in this order, and the turns that led to it
def permutation(n: int, at: int) -> (u64, list[int]):
    p, count = list(range(16)), [0] * 16
    for r in range(n - 1, 0, -1):
        count[r], at = divmod(at, factorial(r))
        p[:r + 1] = p[count[r]:r + 1] + p[:count[r]]
    x: u64 = 0
    for i, element in enumerate(p): x |= u64(15 - element) << 4 * i
    return (x, count)

# Checksum and largest number of reversals of `some` permutations from number `at` on, both even
def fannkuch(n: int, at: int, some: int) -> (int, int):
    p, count = permutation(n, at)
    checksum, most = 0, 0
    for _ in range(some // 2):
        first = p
        p = next_permutation(p, count)
        a, b = flips(first, p)
        p = next_permutation(p, count)
        checksum += a - b
        most = max(most, a, b)
    return (checksum, most)

def main():
    n = int(sys.argv[1])
    checksum, most = fannkuch(n, 0, factorial(n))
    print(f"{checksum}\nPfannkuchen({n}) = {most}")
