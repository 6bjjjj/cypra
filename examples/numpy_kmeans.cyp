# k-means clustering. Runs unchanged with Python and numpy; --time shows the seconds.
import numpy as np
import sys
import time

def make_points(rng, centers, per_center, spread):
    k, d = centers.shape
    return np.concatenate([centers[i] + rng.normal(0.0, spread, (per_center, d)) for i in range(k)])

def assign(points, centers):
    # squared distance of every point to every centre, without a loop: |p|^2 - 2 p.c + |c|^2
    d2 = (points ** 2).sum(axis=1).reshape(-1, 1) - 2.0 * points @ centers.T + (centers ** 2).sum(axis=1)
    return d2.argmin(axis=1), d2.min(axis=1)

def kmeans(points, k, rng, rounds=100):
    centers = points[rng.choice(len(points), k, replace=False)]
    label, dist = assign(points, centers)
    used = 0
    for step in range(rounds):
        used = step + 1
        new = centers.copy()
        for j in range(k):
            mine = points[label == j]
            if len(mine) > 0:
                new[j] = mine.mean(axis=0)
        moved = np.abs(new - centers).max()
        centers = new
        label, dist = assign(points, centers)
        if moved < 1e-9:
            break
    return centers, label, dist.sum(), used

def main():
    rng = np.random.default_rng(7)
    true = np.array([[0.0, 0.0, 0.0], [10.0, 0.0, 5.0], [0.0, 12.0, -3.0], [8.0, 9.0, 1.0], [-7.0, 4.0, 6.0]])
    points = make_points(rng, true, 6000, 1.0)
    start = time.perf_counter()
    best_cost = np.inf
    best, label = true, np.zeros(1, dtype=int)
    for attempt in range(5):
        centers, l, cost, used = kmeans(points, 5, rng)
        print(f"attempt {attempt}: {used} rounds, cost {cost:.4f}")
        if cost < best_cost:
            best_cost, best, label = cost, centers, l
    elapsed = time.perf_counter() - start
    order = np.argsort(best[:, 0])
    print(np.round(best[order], 3))
    print("points per cluster:", np.bincount(label, minlength=5)[order])
    print("largest error of a centre:", np.round(np.abs(np.sort(best, axis=0) - np.sort(true, axis=0)).max(), 4))
    if "--time" in sys.argv: print(f"{elapsed:.3f} s")
main()
