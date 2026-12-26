# own big integers with digits of 45 bits, one pass for a step
import sys

# n1 / d and n2 / d are the bounds of the digits still to come. A term of the series brings them closer, until they agree on a digit. The three
# numbers are lists of equal length, 45 bits to an element, the lowest first. All factors stay below 2**17, so that a product and
# what is carried from the element before fit into 64 bits.
BITS = 45
MASK = (1 << BITS) - 1

# n1, n2, d = n1 * (2k - 1) + 2 * n2, n1 * (k - 1) + n2 * (k + 2), d * (2k + 1)
def next_term(n1: list[int], n2: list[int], d: list[int], k: int):
    c1, c2, c3 = 0, 0, 0
    for i in range(len(n1)):
        x, y = n1[i], n2[i]
        t1 = x *% (2 * k - 1) +% 2 *% y +% c1
        t2 = x *% (k - 1) +% y *% (k + 2) +% c2
        t3 = d[i] *% (2 * k + 1) +% c3
        n1[i], n2[i], d[i] = t1 & MASK, t2 & MASK, t3 & MASK
        c1, c2, c3 = t1 >> BITS, t2 >> BITS, t3 >> BITS
    if c1 | c2 | c3 != 0:
        n1.append(c1)
        n2.append(c2)
        d.append(c3)

# n1, n2 = (n1 - digit * d) * 10, (n2 - digit * d) * 10
def eliminate(n1: list[int], n2: list[int], d: list[int], digit: int):
    c1, c2 = 0, 0
    for i in range(len(n1)):
        q = d[i] *% (10 * digit)
        t1 = n1[i] *% 10 -% q +% c1
        t2 = n2[i] *% 10 -% q +% c2
        n1[i], n2[i] = t1 & MASK, t2 & MASK
        c1, c2 = t1 >> BITS, t2 >> BITS  # may be negative
    if c1 | c2 != 0:
        n1.append(c1)
        n2.append(c2)
        d.append(0)
    while n1[-1] | n2[-1] | d[-1] == 0:
        n1.pop()
        n2.pop()
        d.pop()

# Is n >= q * d?
def fits(n: list[int], d: list[int], q: int) -> bool:
    c = 0
    for i in range(len(n)): c = (n[i] -% d[i] *% q +% c) >> BITS
    return c >= 0

# n // d. The leading elements give the quotient with 12 correct digits; only when it is that close to a whole number all others have a say.
def quotient(n: list[int], d: list[int]) -> int:
    x, y = 0.0, 0.0
    for i in range(len(d) - 1, max(len(d) - 5, -1), -1):
        x = x * (MASK + 1) + n[i]
        y = y * (MASK + 1) + d[i]
    q = round(x / y)
    if abs(x / y - q) > 1e-9: return int(x / y)
    return q if fits(n, d, q) else q - 1

def main():
    n = int(sys.argv[1])
    n1, n2, d = [4], [3], [1]
    digits, k = 0, 1
    while digits < n:
        digit = quotient(n1, d)
        if digit == quotient(n2, d):
            digits += 1
            print(digit, end="" if digits % 10 else f"\t:{digits}\n")
            eliminate(n1, n2, d, digit)
        else:
            next_term(n1, n2, d, k)
            k += 1
    if n % 10: print(" " * (10 - n % 10) + f"\t:{n}")
main()
