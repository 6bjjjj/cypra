# A small neural network that learns: the program of bench/python with as few changes as Numba needs: @njit, arrays of NumPy in place of lists of numbers
import numpy as np
import time
from math import exp

from numba import njit

@njit
def loops(data, want, w1, w2, inputs, hidden, samples, epochs):
    loss = 0.0
    for epoch in range(epochs):
        loss = 0.0
        for s in range(samples):
            row = data[s]
            out = np.zeros(hidden)
            for j in range(hidden):
                w = w1[j]
                a = 0.0
                for i in range(inputs): a += w[i] * row[i]
                out[j] = 1.0 / (1.0 + exp(-a))
            a = 0.0
            for j in range(hidden): a += w2[j] * out[j]
            y = 1.0 / (1.0 + exp(-a))
            e = y - want[s]
            loss += e * e
            g = e * y * (1.0 - y)
            for j in range(hidden):
                h = g * w2[j] * out[j] * (1.0 - out[j])
                w2[j] -= 0.5 * g * out[j]
                w = w1[j]
                for i in range(inputs): w[i] -= 0.5 * h * row[i]
    return loss

@njit
def arrays(x, goal, a, b, n, steps):
    total = 0.0
    for step in range(steps):
        p = np.tanh(x @ a)
        y = 1.0 / (1.0 + np.exp(-(p @ b)))
        e = y - goal
        gb = p.T @ e / n
        ga = x.T @ ((e @ b.T) * (1.0 - p * p)) / n
        b = b - 0.5 * gb
        a = a - 0.5 * ga
        total = (e * e).sum()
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
    t = time.perf_counter(); loops(data, want, w1.copy(), w2.copy(), inputs, hidden, 1, 1); arrays(x, goal, a, b, n, 1); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    loss = loops(data, want, w1, w2, inputs, hidden, samples, 300)
    print("loops", time.perf_counter() - t, "check", round(loss, 6))
    t = time.perf_counter()
    total = arrays(x, goal, a, b, n, 100)
    print("numpy", time.perf_counter() - t, "check", round(float(total), 6))

main()
