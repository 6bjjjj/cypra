# Generator expressions that become a list or a text at once: what is read changes under way, errors before a huge source ends, tests that say what a
# value is, results on several cores; and bisect with places at the limits of 64 bits
from bisect import bisect_left, bisect_right

BIG = 9223372036854775807
def boom(x: int) -> int:
    if x == 5: raise ValueError(f"boom {x}")
    return x
def stop(x: int) -> int:
    if x == 5: raise StopIteration
    return x
g: list[int] = [1, 2, 3]
def seen(i: int) -> int: return sum(g) * 10 + i
class P:
    def __init__(self, n: str, v: int | None): self.n = n; self.v = v
def ok(p: P) -> bool: return p.n != "b"
def half(x: int) -> int | None: return x // 2 if x % 2 == 0 else None

def main():
    global g
    for k in range(5):
        try:
            if k == 0: print(len(list(boom(x) for x in range(10 ** 15))))
            elif k == 1: print(len(sorted(boom(x) for x in range(10 ** 15) if x % 2)))
            elif k == 2: print(len(",".join(str(boom(x)) for x in range(10 ** 15))))
            elif k == 3: print(len(list(stop(x) for x in range(10 ** 15))))
            else: print(len("".join(str(stop(x)) for x in range(10 ** 15))))
        except (ValueError, RuntimeError) as e: print(k, type(e).__name__, e)
    xs = [1, 2, 3, 4, 5, 6]
    print(list(xs.pop() for x in xs), xs)
    g = list(seen(i) for i in range(3)); print(g)
    try: g = list(seen(i) // (2 - i) for i in range(3))
    except ZeroDivisionError: print("unchanged", g)
    ws = ["a", "b", "c"]
    def cut(i: int) -> str:
        if i == 1: ws[2] = "changed to something much longer than two words"
        if i == 3: ws.clear()
        return "q"
    print("".join(ws[i] + cut(i) for i in range(3)))
    try: print("".join(cut(i + 2) + ws[i] for i in range(4)))
    except IndexError as e: print("IndexError", e)
    d = {1: "a", 2: "b"}
    try: print(list(d.pop(k) for k in d))
    except RuntimeError as e: print(e)
    ps: list[P | None] = [P("a", 1), None, P("b", 2), P("c", None)]
    print(",".join(p.n for p in ps if p is not None and ok(p)), sorted(p.v + 1 for p in ps if p is not None and ok(p) and p.v is not None))
    print(list(y + 1 for x in range(9) if (y := half(x)) is not None), list((last := x) for x in range(4)), last)
    fs = list((lambda: x) for x in range(3)); print([f() for f in fs])
    texts = ["a", "bb", "", "é", "seventeen letters", "a text that is much longer than sixteen"]
    print(len("-".join(texts[i * i % 6] for i in range(300000))), sum(list(i * i % 7 for i in range(300000))))

    few = [1, 2, 3]
    for lo, hi in [(0, -2), (1, -BIG - 1), (3, -BIG - 1), (BIG, 0), (BIG, 3), (2, 1)]: print(bisect_left(few, 2, lo, hi), bisect_right([1.0, 2.0, 3.0], 2, lo, hi))
    print(bisect_left(few, 2, BIG), bisect_right(few, 2, 2 ** 62))
    for lo, hi in [(0, BIG), (3, 5), (2, 9)]:
        try: print(bisect_left(few, 9, lo, hi))
        except IndexError as e: print("IndexError", e)
main()
