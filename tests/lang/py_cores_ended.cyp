# What a round sets and somebody reads behind the loop has the value of the round that ended the loop: with break, return, an error that somebody catches, or no more rounds.
import atexit
def work(n: int) -> int:
    t = 0
    for k in range(60): t += (n * k) % 7
    return t
class Box:
    def __init__(self, v: int):
        self.v = v
        self.items = [v]
def halves(n, top):
    f = 0.0
    for x in range(n):
        f = x * 0.5
        k = x
        while k > 1: k = k // 2 if k % 2 == 0 else 3 * k + 1
        if x > top: break
    print(f, k, x)
def all_kinds(n: int, top: int):
    for x in range(n):
        i = work(x)
        s = f"text {i}"
        a = [i, x]
        t = (x, s)
        p = Box(i)
        p.items.append(x)
        if x > top:
            s += " was the last"
            break
    print(i, s, a, t, p.v, p.items, x)
def else_sets(n: int, top: int):
    for x in range(n):
        v = work(x)
        if v > top and x > 20: break
    else: v = -1
    print("else", v, x)
def else_reads(n: int, top: int):
    for x in range(n):
        v = work(x)
        if x > top: break
    else: print("else has", v, x)
    print("behind it", v)
def round_before(n: int, top: int):
    k = -1
    for x in range(n):
        if x > top: break
        k = work(x) + x
    print("before", k, x)
def sometimes(n: int, top: int):
    k, m = -1, -1
    for x in range(n):
        v = work(x)
        if v % 3 == 0: k = v + x
        if v % 2:
            m = x
            if x > top: break
        else: m = -x
    print("sometimes", k, m, v, x)
def in_condition(n: int, top: int):
    u = -1
    for x in range(n):
        if (w := work(x) + x) > top: break
        if x % 7 == 1 and (u := work(x + 1)) > top: break
    print("condition", w, u, x)
def inner(n: int, top: int):
    for x in range(n):
        for j in range(5):
            v = work(x + j)
            if j == x % 6: break
        else:
            v += 1
            if x > top: break
    print("inner", v, j, x)
def same_object(n: int, top: int):
    rows: list[list[int]] = []
    for x in range(n):
        r = [work(x)]
        rows.append(r)
        if x > top: break
    r.append(77)
    print("object", rows[-1], rows[-1] is r, len(rows))
def changed_header(n: int, top: int):
    for x in range(n):
        y = x
        x = work(x) * 2
        if y > top: break
    print("header", x, y)
last, name, seen = 0, "", [0]
def show(what: str): print(what, last, name, seen)
def globals_break(n: int, top: int):
    global last, name, seen
    for x in range(n):
        last = work(x)
        name = f"round {x}"
        seen = [x, last]
        if x > top: break
def globals_return(n: int, top: int) -> int:
    global last, name
    for x in range(n):
        last = work(x) + x
        if x > top: return x
        name = f"after {x}"
    return -1
def globals_error(n: int, top: int):
    global last, name
    for x in range(n):
        name = f"error {x}"
        v = work(x)
        if x > top: raise ValueError("ended")
        last = v
def globals_division(n: int, top: int):
    global last
    for x in range(n):
        v = work(x) // (top - x)
        last = v + x
def called(f, n: int, top: int):
    global last, name
    last, name = -5, "nothing"
    try: print(f(n, top))
    except (ValueError, ZeroDivisionError) as e: print("caught", type(e).__name__)
    show(f"n={n} top={top}:")
def in_finally(n: int, top: int):
    v = -1
    try:
        for x in range(n):
            v = work(x)
            if x > top: raise ValueError("x")
    except ValueError: print("handler", v, x)
    finally: print("finally", v)
box = Box(0)
def fields(n: int, top: int):
    for x in range(n):
        box.v = work(x)
        box.items = [x]
        if x > top: break
for n, top in [(40, 20), (40, 100), (64, 62), (33, 3)]:
    halves(n, top)
    all_kinds(n, top)
    else_sets(n, top * 9)
    else_reads(n, top)
    round_before(n, top)
    sometimes(n, top)
    in_condition(n, top * 11)
    inner(n, top)
    same_object(n, top)
    changed_header(n, top)
    globals_break(n, top)
    show("break")
    called(globals_return, n, top)
    called(lambda n, top: globals_error(n, top), n, top)
    called(lambda n, top: globals_division(n, top), n, top)
    in_finally(n, top)
    fields(n, top)
    print(box.v, box.items)
# at the top level: `first` gets its value in the loop and is used by a function
for q in range(50):
    first = work(q)
    if q == 31: break
def use_first() -> int: return first
print(use_first(), q)
# nobody catches the last error, but a function of atexit still looks
atexit.register(lambda: show("at the end"))
def ends():
    global last
    for x in range(50):
        last = work(x) * 100 + x
        if x == 29: exit(0)
ends()
