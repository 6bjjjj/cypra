import numpy as np
import time
def bench(name, f, reps=30):
    best = 1e9
    start = time.perf_counter()
    k = 0
    while k < 3 or (time.perf_counter() - start < 0.08 and k < 300):
        t = time.perf_counter()
        f()
        best = min(best, time.perf_counter() - t)
        k += 1
    print(f"{name:28} {best * 1e6:12.2f}")
def loop3(a, b, n):
    s = 0.0
    for i in range(n):
        c = a + b
        s += c[0]
    return s
def loopmix(a, b, n):
    s = 0.0
    for i in range(n):
        c = (a * 2 + b) / 3
        s += c.sum()
    return s
def loopdot(a, b, n):
    s = 0.0
    for i in range(n): s += a.dot(b)
    return s
def loopmat(m, v, n):
    for i in range(n):
        v = m @ v
    return v[0]
def loopidx(a, n):
    s = 0.0
    for i in range(n): s += a[i % 10]
    return s
def loopset(a, n):
    for i in range(n): a[i % 10] = i
    return a[0]
def main():
    n = 1000000
    rng = np.random.default_rng(1)
    x = rng.random(n); y = rng.random(n) + 0.5
    k = rng.integers(0, 1000, n)
    m = x.reshape(1000, 1000)
    bench("a*2+1 (1e6)", lambda: x * 2 + 1)
    bench("a+b (1e6)", lambda: x + y)
    bench("a/b (1e6)", lambda: x / y)
    bench("a+b int (1e6)", lambda: k + k)
    bench("a*b int (1e6)", lambda: k * k)
    bench("sqrt (1e6)", lambda: np.sqrt(x))
    bench("exp (1e6)", lambda: np.exp(x), 10)
    bench("sin (1e6)", lambda: np.sin(x), 10)
    bench("a**2 (1e6)", lambda: x ** 2)
    bench("a**1.5 (1e6)", lambda: x ** 1.5, 10)
    bench("a>0.5 (1e6)", lambda: x > 0.5)
    bench("a[a>0.5] (1e6)", lambda: x[x > 0.5], 10)
    bench("where (1e6)", lambda: np.where(x > 0.5, x, y), 10)
    bench("sum (1e6)", lambda: x.sum())
    bench("sum axis=0 (1000x1000)", lambda: m.sum(axis=0))
    bench("sum axis=1 (1000x1000)", lambda: m.sum(axis=1))
    bench("mean+std (1e6)", lambda: x.mean() + x.std(), 10)
    bench("max (1e6)", lambda: x.max())
    bench("argmax (1e6)", lambda: x.argmax())
    bench("int sum (1e6)", lambda: k.sum() + 0.0)
    bench("cumsum (1e6)", lambda: x.cumsum(), 10)
    bench("m + row (1000x1000)", lambda: m + x[:1000])
    bench("m.T copy (1000x1000)", lambda: m.T.copy(), 10)
    bench("m[:, ::2] * 2", lambda: m[:, ::2] * 2, 10)
    bench("a[idx] (1e6)", lambda: x[k], 10)
    bench("sort (1e6)", lambda: np.sort(x), 5)
    bench("sort int (1e6)", lambda: np.sort(k), 5)
    bench("argsort (1e6)", lambda: np.argsort(x), 3)
    bench("unique int (1e6)", lambda: np.unique(k), 3)
    bench("median (1e6)", lambda: np.median(x), 5)
    bench("rng.random 1e6", lambda: rng.random(n), 5)
    bench("rng.normal 1e6", lambda: rng.normal(size=n), 5)
    u = np.array([1.0, 2.0, 3.0]); w = np.array([4.0, 5.0, 6.0]); t = np.arange(10.0); r3 = np.array([[0.5, 0.1, 0.0], [0.2, 0.3, 0.1], [0.0, 0.1, 0.4]])
    bench("1000 x a+b (3)", lambda: loop3(u, w, 1000))
    bench("1000 x (a*2+b)/3 .sum() (10)", lambda: loopmix(t, t, 1000))
    bench("1000 x dot (3)", lambda: loopdot(u, w, 1000))
    bench("1000 x 3x3 @ 3", lambda: loopmat(r3, u, 1000))
    bench("1000 x a[i]", lambda: loopidx(t, 1000))
    bench("1000 x a[i] = v", lambda: loopset(t, 1000))
main()
