# error: calculates with float (64 bits) in an inner loop
@gpu
def f(a: list[f32], n: int):
    parallel for i in range(len(a)):
        x = 0.1
        for k in range(n): x = x * x + 0.3
        a[i] = f32(x)
f([f32(1)], 5)
