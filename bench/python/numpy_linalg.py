import numpy as np
import time
def bench(name, f):
    best = 1e9
    start = time.perf_counter()
    k = 0
    while k < 3 or (time.perf_counter() - start < 0.12 and k < 200):
        t = time.perf_counter()
        f()
        best = min(best, time.perf_counter() - t)
        k += 1
    print(f"{name:28} {best * 1e6:12.2f}")
def main():
    n = 1000000
    rng = np.random.default_rng(1)
    x = rng.random(n); y = rng.random(n) + 0.5
    a = rng.random((500, 500)); b = rng.random((500, 500)); v = rng.random(500)
    c = rng.random((1500, 1500)); d = c[:200, :200]; e = rng.random((100, 100)); g = rng.random((32, 32))
    bench("matmul 32", lambda: g @ g)
    bench("matmul 100", lambda: e @ e)
    bench("matmul 500", lambda: a @ b)
    bench("matmul 1500", lambda: c @ c)
    bench("matvec 500", lambda: a @ v)
    bench("dot 1e6", lambda: x @ y)
    bench("solve 100", lambda: np.linalg.solve(e, v[:100]))
    bench("solve 500", lambda: np.linalg.solve(a, v))
    bench("solve 1500", lambda: np.linalg.solve(c, c[0]))
    bench("inv 100", lambda: np.linalg.inv(e))
    bench("inv 500", lambda: np.linalg.inv(a))
    bench("cholesky 500", lambda: np.linalg.cholesky(a.T @ a + np.eye(500)))
    s = d + d.T
    bench("eigh 200", lambda: np.linalg.eigh(s))
    bench("svd 200", lambda: np.linalg.svd(d))
    bench("qr 200", lambda: np.linalg.qr(d))
    bench("eig 100", lambda: np.linalg.eig(e))
    bench("fft 2**16", lambda: np.fft.fft(x[:65536]))
    bench("fft 1000", lambda: np.fft.fft(x[:1000]))
main()
