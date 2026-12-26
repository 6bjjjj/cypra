# bisect in short and long lists of numbers, sorted or not; generator expressions that become a list or a text at once
from bisect import bisect_left, bisect_right, insort

def numbers(n: int, seed: int) -> list[int]:
    out: list[int] = []
    for _ in range(n):
        seed = (seed * 3877 + 29573) % 139968
        out.append(seed % (n + 3))
    return out

# As the library of Python does it, with what it looks at
def slow(a: list[float], x: float, right: bool) -> int:
    lo, hi = 0, len(a)
    while lo < hi:
        mid = (lo + hi) // 2
        if (not (x < a[mid])) if right else a[mid] < x: lo = mid + 1
        else: hi = mid
    return lo

def main():
    nan = float("nan")
    bad = 0
    for n in [0, 1, 2, 3, 7, 8, 15, 16, 17, 18, 31, 33, 64, 100, 1000]:
        mixed = numbers(n, n + 1)
        whole = sorted(mixed)
        parts = [v / 2 for v in whole]
        rough = [v / 2 for v in mixed]
        holes = [nan if v % 5 == 1 else v / 2 for v in whole]
        total = 0
        for x in range(-1, n + 4):
            total = (total * 31 + bisect_left(whole, x) + 7 * bisect_right(whole, x)) % 1000003
            total = (total * 31 + bisect_left(mixed, x) + 7 * bisect_right(mixed, x)) % 1000003
            y = x / 2 + 0.25 * (x % 2)
            for a in [parts, rough, holes]:
                if bisect_left(a, y) != slow(a, y, False) or bisect_right(a, y) != slow(a, y, True): bad += 1
                total = (total * 31 + bisect_left(a, y) + 7 * bisect_right(a, y)) % 1000003
        for a in [parts, rough, holes]: total = total * 31 + bisect_left(a, nan) + 7 * bisect_right(a, nan)
        print(n, total, bisect_left(whole, 2.5), bisect_right(parts, 1))
    print("wrong:", bad)
    xs = [i // 3 for i in range(60)]
    print([bisect_left(xs, 7, lo, hi) for lo in [0, 5, 21, 22, 40, 60] for hi in [0, 20, 22, 23, 41, 60]])
    print([bisect_right(xs, 7, lo, hi) for lo in [0, 5, 21, 22, 40, 60] for hi in [0, 20, 22, 23, 41, 60]])
    big = [-2 ** 62 - 2 ** 62, -2 ** 62, -1, 0, 1, 2 ** 53, 2 ** 53 + 1, 2 ** 62, 2 ** 62 - 1 + 2 ** 62]
    print([bisect_right(big, x) for x in big], [bisect_left(big, x) for x in big], bisect_left(big, 2.0 ** 53), bisect_right(big, 2.0 ** 53))
    print([bisect_left([-1.0, -0.0, 0.0, 5.0], x) for x in [-0.0, 0.0]], bisect_right([-1.0, -0.0, 0.0, 5.0], -0.0))
    for hi in [61, 70]:
        try: print(bisect_left(xs, 19, 58, hi), bisect_left(xs, 99, 0, hi))
        except IndexError: print("IndexError")
    print(bisect_left(xs, -5, key=lambda v: -v), bisect_right(["a", "b", "b"], "b"), bisect_left([(1, 2), (1, 3)], (1, 3)))
    ys: list[float] = []
    for v in numbers(50, 3): insort(ys, v / 4)
    print(ys == sorted(ys), ys[:5])

    calls: list[int] = []
    def note(k: int) -> str:
        calls.append(k)
        return str(k)
    print("-".join(note(k * j) for k in range(4) if k != 2 for j in range(2 if note(k) != "3" else 0)), calls)
    print(list(k * k for k in range(6) if k % 2), sorted(-k for k in range(4)), "".join(c for c in "abc"), ",".join(str(k) for k in []))
    words = ["", "a", "héllo", "sixteen bytes ..", "a text that is much longer than two words", "fifteen bytes .."[1:]]
    for sep in ["", ", ", words[3]]:
        for n in [0, 1, 6, 40]:
            text = sep.join(words[k * 7 % 6] for k in range(n))
            print(len(text), text[-30:], text == sep.join([words[k * 7 % 6] for k in range(n)]))
    it = iter(["a", "b", "c"])
    def more() -> str: return next(it)
    try: print("".join(more() for _ in range(5)))
    except RuntimeError as e: print("RuntimeError:", e)
    except StopIteration: print("StopIteration")
    it = iter(["a", "b", "c"])
    try: print("".join([more() for _ in range(5)]))
    except RuntimeError as e: print("RuntimeError:", e)
    except StopIteration: print("StopIteration")
    try: print(list(1 // k for k in [1, 0]))
    except ZeroDivisionError as e: print(e)
main()
