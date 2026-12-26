# Linear regression by gradient descent and by least squares. Runs unchanged with Python and numpy; --time shows the seconds.
import numpy as np
import sys
import time

def make_data(rng, n, weights, noise):
    x = rng.normal(size=(n, len(weights))) * np.arange(1, len(weights) + 1)
    return x, x @ weights + 4.0 + rng.normal(0.0, noise, n)

def standardise(x):
    return (x - x.mean(axis=0)) / x.std(axis=0), x.mean(axis=0), x.std(axis=0)

def gradient_descent(x, y, rate, steps):
    n, d = x.shape
    w = np.zeros(d)
    b = 0.0
    losses = np.zeros(steps)
    for i in range(steps):
        error = x @ w + b - y
        losses[i] = (error ** 2).mean()
        w -= rate * 2.0 / n * (x.T @ error)
        b -= rate * 2.0 * error.mean()
    return w, b, losses

def main():
    rng = np.random.default_rng(11)
    weights = np.array([2.0, -1.0, 0.5, 3.0, 0.0, -2.5, 1.25, 0.75])
    x, y = make_data(rng, 100000, weights, 0.5)
    start = time.perf_counter()
    z, mean, scale = standardise(x)
    w, b, losses = gradient_descent(z, y, 0.1, 200)
    # back to the units of x
    w_raw = w / scale
    b_raw = b - (w_raw * mean).sum()
    design = np.column_stack((x, np.ones(len(x))))
    best, residual, rank, singular = np.linalg.lstsq(design, y)
    elapsed = time.perf_counter() - start
    print("loss:", np.round(losses[[0, 1, 5, 20, 199]], 5))
    print("gradient descent:", np.round(w_raw, 4), round(float(b_raw), 4))
    print("least squares:   ", np.round(best[:-1], 4), round(float(best[-1]), 4))
    print("rank", rank, "singular values", np.round(singular, 2))
    r2 = 1.0 - residual[0] / ((y - y.mean()) ** 2).sum()
    print(f"R^2 = {r2:.6f}")
    print("both agree:", np.allclose(w_raw, best[:-1], atol=1e-6), np.allclose(w_raw, weights, atol=0.01))
    if "--time" in sys.argv: print(f"{elapsed:.3f} s")
main()
