# the method of fannkuch_redux_tuned, on all cores
import sys
from fannkuch_redux_tuned import factorial, fannkuch
PARTS = 24                               # divides n! / 2 for every n from 5 on, so that each part has an even number of permutations

def main():
    n = int(sys.argv[1])
    some = factorial(n) // PARTS
    parts = parallel [fannkuch(n, i * some, some) for i in range(PARTS)]
    print(f"{sum(checksum for checksum, _ in parts)}\nPfannkuchen({n}) = {max(most for _, most in parts)}")
