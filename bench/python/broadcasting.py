# Operations between arrays of different shapes: rows, columns, a third dimension
import numpy as np
import time

def main():
    n, m = 1500, 1200
    a = (np.arange(n * m).reshape(n, m) % 97) / 97.0
    row = np.arange(m) / m
    column = (np.arange(n) / n).reshape(n, 1)
    t = time.time()
    total = 0.0
    for k in range(30):
        b = (a - row) * column + k
        c = b / (1.0 + row) - column
        total += float(c.sum())
    print("rows", time.time() - t, "check", round(total / 1e6, 6))
    p = (np.arange(600 * 3).reshape(600, 1, 3) % 53) / 53.0
    q = (np.arange(600 * 3).reshape(1, 600, 3) % 41) / 41.0
    t = time.time()
    total = 0.0
    for k in range(20):
        d = p - q * (1.0 + k)
        total += float(np.sqrt((d * d).sum(axis=2)).sum())
    print("pairs", time.time() - t, "check", round(total / 1e6, 6))

main()
