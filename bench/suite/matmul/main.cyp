# The plain triple loop over flat lists of floats, n = 400, for a chain of products.
# NOTE for the report: Cypra recognises this loop nest and calls its matrix kernel instead (compiler/src/cgen/nest.rs, product);
# g++ and rustc compile the loop as it is written. The program is reported with and without.
# Every number is a small integer, so all sums are exact and the result does not depend on the order of the additions.


def matmul(a, b, n):
    c = [0.0] * (n * n)
    for i in range(n):
        for k in range(n):
            aik = a[i * n + k]
            for j in range(n):
                c[i * n + j] += aik * b[k * n + j]
    return c


def main():
    n = 400
    a = [float((i * 7 + j * 3) % 11 - 5) for i in range(n) for j in range(n)]
    b = [float((i * 2 + j * 5) % 13 - 6) for i in range(n) for j in range(n)]
    trace = 0.0
    corner = 0.0
    for r in range(200):
        c = matmul(a, b, n)
        trace += sum(c[i * n + i] for i in range(n))
        corner += c[(r * 7919) % (n * n)]
        b = [x % 7 - 3 for x in c]
    print(f"trace={trace:.1f} corner={corner:.1f} b0={b[0]:.1f} sum_b={sum(b):.1f}")


if __name__ == "__main__":
    main()
