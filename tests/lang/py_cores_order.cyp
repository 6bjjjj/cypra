# Loops that run on all cores must do everything in the order of the ordinary loop: printing, errors, leaving early, floats, dicts.
import math

def f(x):
    n = 0
    for k in range(30): n += (x * k + 7) % 11
    return n
def bad(x):
    if x == 37: raise ValueError(f"no {x}")
    return f(x)
def slow(x):
    v = 1.0 + x
    for k in range(40): v = math.sqrt(v + k) * 1.5
    return v

def floats(n):
    s = 0.0
    t = 1e16
    for i in range(n):
        s += slow(i)
        t = t + slow(i) - 0.25
    return s, t
def prints(n):
    for i in range(n):
        v = f(i)
        if v % 3 == 0: continue
        print(i, v, end=";")
    print()
def firsts(xs, limit):
    for i, x in enumerate(xs):
        if f(x) > limit: return i, x
    return -1, -1
def until(xs, limit):
    got = []
    for x in xs:
        v = f(x)
        if v > limit: break
        got.append(v)
    else:
        got.append(-1)
    return got
def best(xs):
    m, at, ties = -1, -1, 0
    for i, x in enumerate(xs):
        v = f(x)
        if v > m: m, at, ties = v, i, 0
        elif v == m: ties += 1
    return m, at, ties
def table(xs):
    d = {}
    seen = set()
    for x in xs:
        k = f(x) % 7
        d[k] = d.get(k, 0) + x
        seen.add(f(x))
    return d, len(seen), list(d)
def previous(xs):
    # carries a value from round to round
    last = 0
    out = []
    for x in xs:
        v = f(x)
        out.append(v - last)
        last = v
    return out, last
def caught(n):
    out = [0] * n
    seen = []
    try:
        for i in range(n):
            out[i] = bad(i) + 1
    except ValueError as e: seen.append(str(e))
    count = 0
    try:
        for i in range(n):
            count += 1
            seen.append(str(bad(n - i)))
    except ValueError as e: seen.append(str(e))
    return out, seen, count
def in_rounds(n):
    # an error that a round deals with itself
    out = []
    for i in range(n):
        try: v = bad(i)
        except ValueError: v = -1
        finally: w = f(i)
        out.append((v, w))
    return out
def after(n):
    x = i = -5
    last = None
    for i in range(3, n, 4):
        x = f(i)
        y = x * 2
        if y % 5 == 0: last = y
    return i, x, last
def words(n):
    out = []
    for i in range(n):
        w = "ab" * (i % 5) + str(f(i))
        if len(w) % 2: out.append(w.upper())
        else: out.append(w)
    return out, "".join(w[0] for w in out)
def pairs(xs, ys):
    out = []
    for x, y in zip(xs, ys): out.append((f(x) + y, str(y)))
    return out
def main():
    print(floats(1), floats(2), floats(500))
    prints(60)
    xs = list(range(100, 0, -1))
    print(firsts(xs, 160), firsts(xs, 1000), firsts([], 3))
    print(until(xs, 170), until(xs[:9], 1000), until([], 0))
    print(best(xs), best([3, 3, 3]))
    print(table(xs))
    print(previous(xs[:20]))
    print(caught(50))
    print(in_rounds(45))
    print(after(3), after(4), after(103))
    print(words(40))
    print(pairs(xs, range(17)))
    print(any(f(x) == 160 for x in xs), all(f(x) < 200 for x in xs), any(bad(x) == 1000 for x in range(30)))
    print(max(f(x) for x in xs), min((f(x), x) for x in xs), sorted(xs, key=f)[:5], sum(slow(x) for x in xs))
    try: print(all(bad(x) >= 0 for x in range(90)))
    except ValueError as e: print("caught", e)
    print(all(bad(x) < 0 for x in range(90)))
main()
# lists that grow in the shared loop, before it and after it: their address and length are kept in variables
def grows(n):
    out = [-1]
    names = []
    for r in range(3):
        for i in range(n):
            out.append(f(i) * 10 + r)
            if i % 3 == 0: names.append(f"{r}.{i} is a name longer than fifteen")
        out.append(len(out))
        names.append(str(len(names)))
    return out, len(names), names[-3:], sum(out)
print(grows(1), grows(40))
