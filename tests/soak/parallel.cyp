# Parallel loops of all lengths, with objects, exceptions and loops inside.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

def work(i: int) -> str: return f"{i} " * (i % 20)
def fails(i: int) -> int:
    if i == 700: raise ValueError("no")
    return i
def main():
    rounds = 0
    out = [0.0] * 20000
    while go():
        n = [10, 1000, 20000][rounds % 3]
        total = 0
        parallel for i in range(n):
            out[i] = i * 0.5
            total += i % 7
        xs = parallel [work(i) for i in range(n)]
        if len(xs) != n or out[n - 1] != (n - 1) * 0.5: print("WRONG")
        ys = parallel [{str(j): [j] * 3 for j in range(i % 10)} for i in range(500)]
        if sum([len(y) for y in ys]) != 2250: print("WRONG")
        try:
            zs = parallel [fails(i) for i in range(1000)]
            print("WRONG")
        except ValueError: total += 1
        rounds += 1
    print("rounds", rounds)
