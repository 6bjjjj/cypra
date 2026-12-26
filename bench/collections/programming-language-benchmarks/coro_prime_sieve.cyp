# a chain of generators
import sys

def numbers() -> Iterator[int]:
    i = 2
    while True:
        yield i
        i += 1

def without_multiples(source: Iterator[int], prime: int) -> Iterator[int]:
    for i in source:
        if i % prime != 0: yield i

def main():
    chain = numbers()
    for _ in range(int(sys.argv[1])):
        prime = next(chain)
        print(prime)
        chain = without_multiples(chain, prime)
main()
