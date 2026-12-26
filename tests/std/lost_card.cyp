# Run by tests/cards.py with CYPRA_GPU_LIMITS=lose=5: the card stops working while the program runs. It gets one error and can go on, on the processor.
import gpu
@gpu
def grow(a: gpu.Array[f32], k: f32):
    parallel for i in range(len(a)): a[i] += k
@gpu
def twice(a: list[int], out: list[int]):
    parallel for i in range(len(a)): out[i] = a[i] * 2
gpu._all(True)
a = gpu.zeros(1000)
for step in range(12):
    try:
        grow(a, 1)
        a[0] = a[0] + 1
    except RuntimeError: print("one error, after", step, "steps")
print(gpu.available(), "stopped working" in gpu.reason())
b = gpu.zeros(100)
for i in range(3): grow(b, 2)
out = [0] * 5
twice([1, 2, 3, 4, 5], out)
print(b.sum(), out, gpu.array([f32(1), 2]).sum())
