# What CUDA is used for: sums, running sums, histograms, sparse matrices, products of matrices. more.cu is the same in CUDA C++ with NVIDIA's libraries.
#     cypra run more.cyp
import gpu
import time

@gpu
def count(keys, hist):
    parallel for i in range(len(keys)): hist[keys[i] % 256] += 1

@gpu
def sparse(start, column, value, x, y):
    parallel for i in range(len(y)):
        s = 0.0
        for k in range(start[i], start[i + 1]): s += value[k] * x[column[k]]
        y[i] = s

print("on", gpu.name(), "|", gpu.reason())
def report(name: str, check: float, rounds: int, f):
    time.sleep(1)  # the card is allowed 70 W: every calculation of every program starts after the same rest
    f()
    gpu.sync()
    all: list[float] = []
    until = time.perf_counter() + (1.0)
    while len(all) < 2 or time.perf_counter() < until:
        t = time.perf_counter()
        f()
        gpu.sync()
        all.append(time.perf_counter() - t)
    all.sort()
    print(f"{name} {all[0] / rounds * 1000:.4f} {check:.6g}")  # the quickest, and the one in the middle
    print(f"~{name} {all[len(all) // 2] / rounds * 1000:.4f} {check:.6g}")

N, M, R = 1 << 24, 1024, 1000000
rng = gpu.Random(7)
a = gpu.array([f32(rng.bits() % 1000) / 1024 for i in range(N)])
totals = [0.0]
def add(): totals[0] += float(a.sum())
report("sum", float(a.sum()) / 1e6, 1, add)
runs = [gpu.cumsum(a)]
def scan(): runs[0] = gpu.cumsum(a)
report("running_sum", float(runs[0][1000]), 1, scan)

keys = gpu.array([rng.bits() for i in range(N)])
hist = gpu.zeros(256, u32)
def tally():
    hist.fill(0)
    count(keys, hist)
tally()
report("histogram", float(hist[17]), 1, tally)

start: list[u32] = []
column: list[u32] = []
value: list[f32] = []
for i in range(R):
    start.append(u32(len(column)))
    for k in range(4 + int(rng.bits() % 25)):
        column.append(rng.bits() % u32(R))
        value.append(f32(k + 1))
start.append(u32(len(column)))
s, c, v, x, y = gpu.array(start), gpu.array(column), gpu.array(value), gpu.array([f32(i % 13) for i in range(R)]), gpu.zeros(R)
sparse(s, c, v, x, y)
report("sparse", float(y[12345]), 1, lambda: sparse(s, c, v, x, y))

p = gpu.array([[f32((i * 7 + j * 3) % 10) for j in range(M)] for i in range(M)])
q = gpu.array([[f32((i + j * 5) % 7) for j in range(M)] for i in range(M)])
made = [p @ q]
def multiply(): made[0] = p @ q
report("library_product", float(made[0][17, 33]), 1, multiply)
