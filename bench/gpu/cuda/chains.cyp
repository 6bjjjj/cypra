# Expressions of whole arrays, as one writes them with NumPy: every row is one loop on the card. chains.cu has the kernels that an expert writes for them, and
# NVIDIA's libraries used for one operation after the other.
#     cypra run chains.cyp
import gpu
import time

print("on", gpu.name(), "|", gpu.reason())
def report(name: str, check: float, rounds: int, f):
    f()
    gpu.sync()
    best = 1e9
    until = time.perf_counter() + 1.5
    for k in range(200):
        t = time.perf_counter()
        f()
        gpu.sync()
        best = min(best, time.perf_counter() - t)
        if k >= 1 and time.perf_counter() > until: break
    print(f"{name} {best / rounds * 1000:.4f} {check:.6g}")

N = 1 << 24
rng = gpu.Random(7)
x = gpu.array([f32(rng.bits() % 1000) / 1024 for i in range(N)])
z = gpu.array([f32(rng.bits() % 1000) / 1024 for i in range(N)])

y = [1.5 * x + 0.25 * z - 3.0]
def axpy(): y[0] = 1.5 * x + 0.25 * z - 3.0
report("axpy", float(y[0][1000]), 1, axpy)

totals = [0.0]
def distance(): totals[0] += float(((x - z) * (x - z)).sum())
report("distance", float(((x - z) * (x - z)).sum()) / 1e6, 1, distance)

g = [gpu.exp(-(x * x) * 0.5) * z + gpu.sqrt(x + 1.0)]
def gauss(): g[0] = gpu.exp(-(x * x) * 0.5) * z + gpu.sqrt(x + 1.0)
report("gauss", float(g[0][1000]), 1, gauss)
