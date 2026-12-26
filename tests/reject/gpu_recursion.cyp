# error: calls itself
def fact(n: int) -> int: return 1 if n < 2 else n * fact(n - 1)
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)): a[i] = fact(i)
f([1, 2])
