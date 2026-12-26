# Takeuchi function: nothing but calls and recursion, no memory, no floats.


def tak(x: int, y: int, z: int) -> int:
    if y < x:
        return tak(tak(x - 1, y, z), tak(y - 1, z, x), tak(z - 1, x, y))
    return z


def main():
    total = 0
    for n in range(1, 12):
        result = tak(3 * n, 2 * n, n)
        print(f"tak({3 * n}, {2 * n}, {n}) = {result}")
        total += result
    print(f"total {total}")


if __name__ == "__main__":
    main()
