import numpy as np, time
a = np.arange(1000001, dtype=np.float64)
b = np.ones(1000000)
best = 1e9
for i in range(60):
    t = time.perf_counter()
    a[1:] += b
    best = min(best, time.perf_counter() - t)
print(a[:4], a[-1], best < 1.0)
m = np.zeros((4, 5))
m[1:3, ::2] += 1.5
m[:, 0] -= 1
m[2] *= 2
m[0, 0] += 7
print(m)
c = np.array([1, 2, 3, 4])
c[1:3] += 10
c[c > 5] -= 1
print(c)
try:
    c[1:3] += 0.5
    print("no error")
except TypeError as e: print("TypeError")
a[2:6] = a[1:5]
print(a[:8])
import sys
b = np.zeros((3, 4))
b[:, :] = np.arange(4.0)
b[1:, 1:] += b[0, 1:]
b[:] = b[:]
b[:2] = b[1:]
print(b)
