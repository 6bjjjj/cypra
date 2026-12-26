# lists of int
import sys

# Goes through all permutations of 0 .. n - 1 in the prescribed order. For each: how often can the first q + 1 elements be reversed, where q
# is the element in front, until 0 is in front? The checksum adds and subtracts these numbers in turns.
def fannkuch(n: int) -> (int, int):
    order = list(range(n))
    count = [0] * n
    checksum, most, even = 0, 0, True
    while True:
        if order[0] != 0:
            p = order.copy()
            flips = 0
            while (q := p[0]) != 0:
                i, j = 0, q
                while i < j:
                    p[i], p[j] = p[j], p[i]
                    i += 1
                    j -= 1
                flips += 1
            most = max(most, flips)
            checksum += flips if even else -flips
        even = not even
        # the next permutation: the first r + 1 elements move one place to the left, for the first r whose turn is not over
        r = 1
        while True:
            if r == n: return (checksum, most)
            first = order[0]
            for i in range(r): order[i] = order[i + 1]
            order[r] = first
            count[r] += 1
            if count[r] <= r: break
            count[r] = 0
            r += 1

def main():
    n = int(sys.argv[1])
    checksum, most = fannkuch(n)
    print(f"{checksum}\nPfannkuchen({n}) = {most}")
main()
