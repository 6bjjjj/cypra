# a helper that remembers what it has seen
SEEN: dict[str, list[int]] = {}
def remember(k: str, v: list[int]) -> list[int]:
    SEEN[k] = v
    return v
PRIMES = [2, 3, 5, 7]
def work(k: int) -> int: return PRIMES[k]
def main():
    ts = [spawn work(k) for k in range(3)]
    a = remember("primes", PRIMES)
    b = remember("mine", [1])
    b.append(2)
    print([t.join() for t in ts], a, b, len(SEEN))
main()
