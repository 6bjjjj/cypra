# A small neural network that learns, once with loops and once with matrices, for Numba, one thread
import time
import numpy as np
from numba import njit

# The check values stay equal with fastmath, so it is on
FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

# Numba from pip has no vector exp and tanh (that needs Intel's SVML, which these packages leave out):
# math.exp and np.tanh are then one call of the C library for every number. The two functions below are
# plain arithmetic, so LLVM turns the loops around them into SIMD: 4 and 8 times as quick for each number.
# They are right to 3 units in the last place; for that they do without the reordering part of fastmath.
EXACT = dict(fastmath={"contract", "nnan", "ninf", "nsz", "arcp"}, error_model="numpy", boundscheck=False)
TERMS = [1.0]
for _i in range(1, 14):
    TERMS.append(TERMS[-1] / _i)
TERMS = tuple(TERMS)            # 1 / i!
LOG2E = 1.4426950408889634
LN2_HIGH, LN2_LOW = 0.693145751953125, 1.42860682030941723212e-6

@njit(inline="always", **EXACT)
def power_of_two(k):
    return np.int64((np.int64(k) + 1023) << 52).view(np.float64)

@njit(**EXACT)
def exp(x):
    x = min(max(x, -708.0), 709.0)
    k = np.floor(x * LOG2E + 0.5)
    r = (x - k * LN2_HIGH) - k * LN2_LOW
    p = TERMS[12]
    p = p * r + TERMS[11]; p = p * r + TERMS[10]; p = p * r + TERMS[9]; p = p * r + TERMS[8]
    p = p * r + TERMS[7]; p = p * r + TERMS[6]; p = p * r + TERMS[5]; p = p * r + TERMS[4]
    p = p * r + TERMS[3]; p = p * r + TERMS[2]; p = p * r + 1.0; p = p * r + 1.0
    return p * power_of_two(k)

@njit(**EXACT)
def tanh(x):
    # e = exp(2x) - 1 without loss near 0, then tanh(x) = e / (e + 2)
    x = min(max(2.0 * x, -80.0), 80.0)
    k = np.floor(x * LOG2E + 0.5)
    r = (x - k * LN2_HIGH) - k * LN2_LOW
    p = TERMS[13]
    p = p * r + TERMS[12]; p = p * r + TERMS[11]; p = p * r + TERMS[10]; p = p * r + TERMS[9]
    p = p * r + TERMS[8]; p = p * r + TERMS[7]; p = p * r + TERMS[6]; p = p * r + TERMS[5]
    p = p * r + TERMS[4]; p = p * r + TERMS[3]; p = p * r + TERMS[2]; p = p * r + 1.0
    s = power_of_two(k)
    e = p * r * s + (s - 1.0)
    return e / (e + 2.0)

@njit(**FAST)
def learn(data, want, w1, w2, epochs):
    # The sizes come from the arrays: with constants LLVM unrolls the short loops before it can vectorize
    # them, and that takes more than twice as long.
    samples, inputs = data.shape
    hidden = w2.shape[0]
    # The weights turned round, one row for every input: the inner loops run over the 32 hidden cells
    # (whole registers) and need no sum across a register. Turning them is inside the clock.
    w = np.empty((inputs, hidden))
    for j in range(hidden):
        for i in range(inputs):
            w[i, j] = w1[j, i]
    out = np.empty(hidden)
    h = np.empty(hidden)
    loss = 0.0
    for epoch in range(epochs):
        loss = 0.0
        for s in range(samples):
            for j in range(hidden):
                out[j] = 0.0
            for i in range(0, inputs, 4):       # four inputs at a time: a quarter of the loads and stores of out
                r0 = data[s, i]; r1 = data[s, i + 1]; r2 = data[s, i + 2]; r3 = data[s, i + 3]
                for j in range(hidden):
                    out[j] += w[i, j] * r0 + w[i + 1, j] * r1 + w[i + 2, j] * r2 + w[i + 3, j] * r3
            a = 0.0
            for j in range(hidden):
                o = 1.0 / (1.0 + exp(-out[j]))
                out[j] = o
                a += w2[j] * o
            y = 1.0 / (1.0 + exp(-a))
            e = y - want[s]
            loss += e * e
            g = e * y * (1.0 - y)
            for j in range(hidden):
                o = out[j]
                h[j] = 0.5 * g * w2[j] * o * (1.0 - o)
                w2[j] -= 0.5 * g * o
            for i in range(inputs):
                r = data[s, i]
                for j in range(hidden):
                    w[i, j] -= h[j] * r
    for j in range(hidden):
        for i in range(inputs):
            w1[j, i] = w[i, j]
    return loss

@njit(**FAST)
def between(p, b, goal, gb):
    """Everything between the two matrix products, sample after sample, so that no temporary array is made.
    p comes in as x @ a and goes out as (e @ b.T) * (1 - tanh(p) ** 2)"""
    samples, hidden = p.shape
    total = 0.0
    for s in range(samples):
        q = 0.0
        for j in range(hidden):
            t = tanh(p[s, j])
            p[s, j] = t
            q += t * b[j]
        e = 1.0 / (1.0 + exp(-q)) - goal[s]
        total += e * e
        for j in range(hidden):
            t = p[s, j]
            gb[j] += t * e
            p[s, j] = e * b[j] * (1.0 - t * t)
    return total

@njit(**FAST)
def matrices(x, goal, a, b, steps, block):
    # The samples go through in blocks, so that p stays in the cache between the two products.
    # The products are np.dot with "out", that is OpenBLAS; loops of our own were not quicker.
    n, d = x.shape
    hidden = a.shape[1]
    a = a.copy()
    b = b[:, 0].copy()
    goal = goal[:, 0].copy()
    p = np.empty((block, hidden))
    ga = np.empty((d, hidden))
    part = np.empty((d, hidden))
    gb = np.empty(hidden)
    total = 0.0
    for step in range(steps):
        total = 0.0
        ga[:] = 0.0
        gb[:] = 0.0
        for k in range(0, n, block):
            xk = x[k:k + block]
            np.dot(xk, a, p)
            total += between(p, b, goal[k:k + block], gb)
            np.dot(xk.T, p, part)
            for i in range(d):
                for j in range(hidden):
                    ga[i, j] += part[i, j]
        for j in range(hidden):
            b[j] -= 0.5 / n * gb[j]
        for i in range(d):
            for j in range(hidden):
                a[i, j] -= 0.5 / n * ga[i, j]
    return total

def main():
    inputs, hidden, samples = 16, 32, 200
    data = np.array([[float((s * (i + 3) + i * i) % 29) / 29.0 for i in range(inputs)] for s in range(samples)])
    want = np.array([1.0 if sum(row) > inputs / 2 else 0.0 for row in data.tolist()])
    w1 = np.array([[float((i * 31 + j * 17) % 23) / 23.0 - 0.5 for i in range(inputs)] for j in range(hidden)])
    w2 = np.array([float((j * 7) % 13) / 13.0 - 0.5 for j in range(hidden)])
    n, d, h = 1000, 64, 128
    x = (np.arange(n * d).reshape(n, d) * 7 % 31) / 31.0
    goal = (x.sum(axis=1) > d / 2).reshape(n, 1) * 1.0
    a = (np.arange(d * h).reshape(d, h) * 13 % 37) / 370.0 - 0.05
    b = (np.arange(h).reshape(h, 1) * 11 % 19) / 190.0 - 0.05

    t = time.perf_counter()
    learn(data[:2].copy(), want[:2].copy(), w1.copy(), w2.copy(), 1)
    matrices(x[:100].copy(), goal[:100].copy(), a, b, 1, 100)
    compiled = time.perf_counter() - t

    t = time.perf_counter()
    loss = learn(data, want, w1, w2, 300)
    t = time.perf_counter() - t
    print("loops", t, "check", round(loss, 6))
    t = time.perf_counter()
    total = matrices(x, goal, a, b, 100, 100)
    t = time.perf_counter() - t
    print("numpy", t, "check", round(total, 6))
    print("compile", compiled)

if __name__ == "__main__":
    main()
