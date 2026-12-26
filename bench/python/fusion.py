# One expression of many operations on whole arrays: a compiler can make one loop of it
import numpy as np
import time

def main():
    n = 1000000
    x = np.arange(n) / n
    y = np.arange(n) % 1000 / 1000.0
    z = 1.0 - x
    t = time.time()
    total = 0.0
    for k in range(40):
        r = 3.0 * x * x + 2.0 * y * z - (x + y) * 0.5 + (z - 0.25) * (z - 0.25) + k
        total += float(r.sum())
    print("polynomial", time.time() - t, "check", round(total / 1e6, 6))
    t = time.time()
    total = 0.0
    for k in range(20):
        r = np.sqrt(x * x + y * y + z * z) / (1.0 + np.abs(x - y) * k)
        total += float(r.sum())
    print("root", time.time() - t, "check", round(total / 1e6, 6))

main()
