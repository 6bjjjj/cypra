# error: expected list[int]
def f(a: list[u32], b: list[list[u32]]) -> int:
    x, z = a, b[0]
    k = 3
    z.append(k)
    return len(x) + len(z)
print(f([1], [[2]]))
