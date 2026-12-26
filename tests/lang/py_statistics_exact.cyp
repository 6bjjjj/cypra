# mean, variance and stdev are rounded once, like Python's, which computes with fractions: the same bits for all kinds of numbers
import random, statistics as st
r = random.Random(11)
def data(kind: int, n: int) -> list[float]:
    if kind == 0: return [float(r.randrange(0, 5000) * 100) for i in range(n)]
    if kind == 1: return [r.randrange(0, 100000) / 2 for i in range(n)]
    if kind == 2: return [r.random() for i in range(n)]
    if kind == 3: return [r.random() * 1000 - 500 for i in range(n)]
    if kind == 4: return [r.random() * 10.0 ** r.randrange(-12, 12) for i in range(n)]
    if kind == 5: return [1e6 + r.random() for i in range(n)]
    if kind == 6: return [r.randrange(1, 100) / 10 for i in range(n)]
    if kind == 7: return [r.randrange(10000, 99999) / 100 for i in range(n)]
    if kind == 9: return [r.random() * 1e-290 for i in range(n)]
    if kind == 10: return [1.0 + r.randrange(-3, 4) * 2.0 ** -52 for i in range(n)]
    if kind == 11: return [0.1] * n
    if kind == 12: return [r.random() * 2.0 ** r.randrange(-60, 60) * r.choice([-1, 1]) for i in range(n)]
    if kind == 13: return [float(r.randrange(0, 3)) for i in range(n)]
    if kind == 14: return [r.choice([1e16, 1.0, -1e16, 3.0, 0.1]) for i in range(n)]
    return [float(r.randrange(-(1 << 62), 1 << 62)) for i in range(n)]
def show(kind: int, what: str, f):
    try: print(kind, what, repr(f()))
    except Exception as e: print(kind, what, "error")
for kind in (0, 1, 2, 3, 4, 5, 6, 7, 9, 10, 11, 12, 13, 14, 15):
    for t in range(40):
        xs = data(kind, r.choice([2, 3, 5, 10, 37, 100]))
        show(kind, "mean", lambda: st.mean(xs))
        show(kind, "stdev", lambda: st.stdev(xs))
        show(kind, "variance", lambda: st.variance(xs))
        show(kind, "pvariance", lambda: st.pvariance(xs))
        show(kind, "pstdev", lambda: st.pstdev(xs))
        show(kind, "xbar", lambda: st.variance(xs, xs[0]))
        show(kind, "xroot", lambda: st.pstdev(xs, xs[-1]))
print(st.mean([1, 2, 4]), st.stdev([1, 2, 4]), st.mean((1.5, 2.5)), st.mean(x / 3 for x in range(10)), st.pstdev({3, 5, 9}), st.stdev([0.1, 0.1]), st.mean([1e308, 1e308, 1e308]), st.stdev([1e200, 3e200, 2e200]))
print(random.Random(3).randrange(-(1 << 62), 1 << 62))
none: list[float] = []
for f in (lambda: st.mean(none), lambda: st.stdev([1.0]), lambda: st.pvariance(none)):
    try: print(f())
    except st.StatisticsError as e: print(type(e).__name__)
