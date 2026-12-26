# BigInt
import sys
from bigint import big

# The digits of pi one by one: the terms of a series make the two bounds num / den and (num + acc) / den narrower, until they agree on a digit
def main():
    n = int(sys.argv[1])
    acc, den, num = big(0), big(1), big(1)
    digits = 0
    k = 0
    while digits < n:
        k += 1
        acc = (acc + num * 2) * (2 * k + 1)
        den *= 2 * k + 1
        num *= k
        if num > acc: continue
        digit = (num * 3 + acc) // den
        if digit != (num * 4 + acc) // den: continue
        digits += 1
        print(digit, end="" if digits % 10 else f"\t:{digits}\n")
        acc = (acc - den * digit) * 10
        num *= 10
    if n % 10: print(" " * (10 - n % 10) + f"\t:{n}")
main()
