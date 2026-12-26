# many wide values at once: more than 16 registers, so that some of them wait on the stack. That is where gcc for Windows used instructions that
# need an alignment it does not provide (gcc bug 54412)
def heavy(a: list[float], b: list[float], o: list[float]):
    for i in range(len(o)):
        x, y = a[i], b[i]
        p0, p1, p2, p3 = x * 1.5 + y, x * 2.5 - y, y * 3.5 + x, y * 4.5 - x
        q0, q1, q2, q3 = p0 * p1 + 0.25, p1 * p2 + 0.5, p2 * p3 + 0.75, p3 * p0 + 1.25
        r0, r1, r2, r3 = q0 - p2, q1 - p3, q2 - p0, q3 - p1
        s0, s1, s2, s3 = r0 * q3 + p0 * p3, r1 * q2 + p1 * p0, r2 * q1 + p2 * p1, r3 * q0 + p3 * p2
        t0, t1, t2, t3 = s0 + r3 * p1, s1 + r2 * p2, s2 + r1 * p3, s3 + r0 * p0
        o[i] = (t0 * s3 - t1 * s2) + (t2 * s1 - t3 * s0) + (r0 * r1 - r2 * r3) + (q0 + q1 + q2 + q3) * (p0 - p1 + p2 - p3) + x * y
def heavy32(a: list[int], o: list[int]):
    for i in range(len(o)):
        x = a[i] & 0xFFFF
        b, c, d, e = x ^ 0x5A5A, x & 0x0FF0, x | 0x1234, (x >> 3) ^ 0x77
        f, g, h, k = b & c | d, c ^ d & e, d | e & b, e ^ b | c
        l, m, n, q = f ^ g >> 2, g | h >> 1, h & k ^ b, k ^ f >> 3
        o[i] = (l ^ m & n | q) + (f & h ^ k | g) + (b ^ e) + (l & q) + (m | n) + x
def deep(n: int, a: list[float], o: list[float]) -> float:     # from stacks of every alignment
    if n == 0:
        heavy(a, a, o)
        return o[len(o) // 2]
    t = [float(n)] * (n % 7 + 1)
    return deep(n - 1, a, o) + t[-1]
def main():
    for n in [0, 1, 3, 4, 5, 7, 8, 9, 15, 16, 17, 31, 33, 64, 100, 1001]:
        a = [(i * 37 % 101) / 7.0 for i in range(n)]
        b = [(i * 53 % 97) / 3.0 for i in range(n)]
        o = [0.0] * n
        heavy(a, b, o)
        c = [i * 7919 for i in range(n)]
        r = [0] * n
        heavy32(c, r)
        print(n, sum(o, 0.0), sum(r))
    a = [i / 3 for i in range(40)]
    print([deep(k, a, [0.0] * 40) for k in range(40)][-1])
main()
