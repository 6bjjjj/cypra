# A small neural network that learns, once with loops over lists and once with numpy
import numpy as np
import time
from math import exp

def main():
    inputs, hidden, samples = 16, 32, 200
    data = [[float((s * (i + 3) + i * i) % 29) / 29.0 for i in range(inputs)] for s in range(samples)]
    want = [1.0 if sum(row) > inputs / 2 else 0.0 for row in data]
    w1 = [[float((i * 31 + j * 17) % 23) / 23.0 - 0.5 for i in range(inputs)] for j in range(hidden)]
    w2 = [float((j * 7) % 13) / 13.0 - 0.5 for j in range(hidden)]
    t = time.time()
    loss = 0.0
    for epoch in range(300):
        loss = 0.0
        for s in range(samples):
            row = data[s]
            out = [0.0] * hidden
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
    print("loops", time.time() - t, "check", round(loss, 6))
    n, d, h = 1000, 64, 128
    x = (np.arange(n * d).reshape(n, d) * 7 % 31) / 31.0
    goal = (x.sum(axis=1) > d / 2).reshape(n, 1) * 1.0
    a = (np.arange(d * h).reshape(d, h) * 13 % 37) / 370.0 - 0.05
    b = (np.arange(h).reshape(h, 1) * 11 % 19) / 190.0 - 0.05
    t = time.time()
    total = 0.0
    for step in range(100):
        p = np.tanh(x @ a)
        y = 1.0 / (1.0 + np.exp(-(p @ b)))
        e = y - goal
        gb = p.T @ e / n
        ga = x.T @ ((e @ b.T) * (1.0 - p * p)) / n
        b = b - 0.5 * gb
        a = a - 0.5 * ga
        total = float((e * e).sum())
    print("numpy", time.time() - t, "check", round(total, 6))

main()
