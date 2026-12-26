# Many threads that come and go, with arguments and results of all sizes, some never joined, some with exceptions.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

def small(k: int) -> int: return k * 2
def big(xs: list[str], k: int) -> dict[str, int]: return {x + str(k): len(x) for x in xs}
def fails(k: int) -> int:
    if k % 3 == 0: raise ValueError(f"no {k}")
    return k
def inner(k: int) -> int:
    ts = [spawn small(i + k) for i in range(4)]
    return sum([t.join() for t in ts])
def main():
    rounds = 0
    words = [f"a word that is long enough {i}" for i in range(200)]
    while go():
        ts = [spawn small(i) for i in range(20)]
        if sum([t.join() for t in ts]) != 380: print("WRONG")
        us = [spawn big(words, i) for i in range(4)]
        if sum([len(u.join()) for u in us]) != 800: print("WRONG")
        bad = 0
        for t in [spawn fails(i) for i in range(9)]:
            try: t.join()
            except ValueError: bad += 1
        if bad != 3: print("WRONG")
        if (spawn inner(5)).join() != 52: print("WRONG")
        for i in range(3): spawn small(i)
        t = spawn big(words, 1)
        rounds += 1
    print("rounds", rounds)
