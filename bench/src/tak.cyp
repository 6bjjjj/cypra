# Pure call overhead: no work besides recursion that cannot be simplified away.
def tak(x: int, y: int, z: int) -> int:
    return z if y >= x else tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y))
print(sum(tak(n, 16, 8) for n in range(20, 31)))
