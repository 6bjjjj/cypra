# What goes wrong in a round of a loop that runs on all cores goes wrong as in the ordinary loop, also when later rounds never end.
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
def forever(n: int) -> int:
    if n == 5: raise ValueError(f"five of {n}")
    k = n
    while n > 5: k = k * 3 % 1000003 + 1   # never ends
    return work(n)
def endless(n: int) -> int:
    if n == 3: return 1 // (n - 3)
    if n > 3:
        big = [n]
        while True:
            big.append(len(big) % 100)
            if len(big) > 100000: big = [n]
    return n
def deep(n: int, k: int) -> int: return 0 if k == 0 else 1 + deep(n, k - 1)
def without_end(n: int) -> int: return 1 + without_end(n + 1) if n > 0 else 0

def sums():
    try: print(sum(forever(i) for i in range(1000)))
    except ValueError as e: print("sum:", e)
    out: list[int] = []
    try:
        for i in range(100): out.append(forever(i))
    except ValueError as e: print("append:", e, len(out), out == [work(i) for i in range(5)])
def places():
    xs = [i for i in range(400)]
    try:
        for i in range(400): xs[i] = xs[i] * 2 + forever(i) - work(i)
    except ValueError as e: print("places:", e, xs[:8], xs[399])
    try:
        for i in range(50): xs[i] += endless(i)
    except ZeroDivisionError as e: print("places:", e, xs[:8], sum(xs))
def printing():
    try:
        for i in range(64): print("round", i, endless(i))
    except ZeroDivisionError as e: print("printing:", e)
def leaving():
    for i in range(100000):
        if work(i) > 590: break
        if i > 5: forever(i)
    print("left at", i)
def first(limit: int) -> int:
    for i in range(1000):
        if work(i) >= limit: return i
        if i >= 20: forever(i)
    return -1
def found() -> bool: return any(forever(i + 6) == 1 if i > 3 else work(i) > 500 for i in range(100))
def stack():
    print("deep:", sum(deep(i, 100000) for i in range(40)))
    try: print(sum(without_end(i) if i > 30 else forever(i) for i in range(40)))
    except ValueError as e: print("before the stack is full:", e)
def overflow():
    top = 9223372036854775807
    total = top - 1000
    try:
        for i in range(100): total += work(i) % 50
    except OverflowError as e: print("overflow:", e, total)
    total = top - 10
    for i in range(100): total += (work(i) % 3 - 1) * (1 if i % 2 else -1)
    print(total)
    total = 1
    try:
        for i in range(1, 100): total *= work(i) % 5 + 1
    except OverflowError as e: print("overflow:", e, total)
    small: u8 = 250
    try:
        for i in range(100): small += u8(work(i) % 2)
    except OverflowError as e: print("overflow:", e, small)
    low: i16 = 0
    for i in range(200): low += i16((work(i) % 300) * (1 if i % 2 else -1))
    print(low)
    wide: u64 = 18446744073709548615
    try:
        for i in range(100): wide += u64(work(i) % 100)
    except OverflowError as e: print("overflow:", e, wide)
def nested():
    seen = []
    for k in range(3):
        try:
            for i in range(20):
                if i == 10 + k: raise KeyError(str(i))
                seen.append(work(i) + k)
        except KeyError as e: seen.append(-int(e.message.strip("'")))
        finally: seen.append(1000 + k)
    print(seen)
def main():
    sums()
    places()
    printing()
    leaving()
    print(first(585), first(590), found())
    stack()
    overflow()
    nested()
    xs = [work(i) for i in range(10)]
    for i in range(12): xs[i] = 100 // (8 - i)
main()
