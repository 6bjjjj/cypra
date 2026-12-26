import os, zlib
ONLY = os.environ.get("ONLY", "")        # one kind of case: D, O, C or S
def data(R):
    n = R.choice([R.randint(0, 12), R.randint(0, 300), R.randint(0, 3000), R.randint(0, 30000)]); k = R.randint(0, 4)
    if k == 0: return R.randbytes(n)
    if k == 1: return bytes(R.choice(b"ab c") for _ in range(n))
    if k == 2: return bytes([R.randint(0, 255)]) * n
    if k == 3: return (b"The quick brown fox jumps over the lazy dog. " * 700)[:n]
    out = bytearray(R.randbytes(5))
    while len(out) < n: d = R.randint(1, min(len(out), 32768)); m = R.randint(3, 258); out += (out[-d:] * (m // d + 1))[:m] if R.random() < .8 else R.randbytes(R.randint(1, 9))
    return bytes(out[:n])
def packed(R, wbits, zdict):
    d = data(R); c = zlib.compressobj(R.randint(0, 9), 8, wbits, R.randint(1, 9), R.choice([0, 0, 0, 1, 2, 3, 4]), *([zdict] if zdict and wbits < 16 else [])); out = b""; i = 0
    while i < len(d):
        k = R.choice([len(d), R.randint(1, 2000)]); out += c.compress(d[i:i + k]); i += k
        if R.random() < .3: out += c.flush(R.choice([1, 2, 3]))
    return out + c.flush()
def broken(R, z):
    z = bytearray(z)
    for _ in range(R.choice([0, 1, 1, 1, 2])):
        k = R.randint(0, 6); i = R.randint(0, len(z))
        if k <= 1: z = z[:i]
        elif k == 2 and z: z[min(i, len(z) - 1)] ^= 1 << R.randint(0, 7)
        elif k == 3: z = z[i:]
        elif k == 4: z += R.randbytes(R.randint(1, 9))
        elif k == 5: z[i:i] = R.randbytes(1)
        elif k == 6 and z: z[:R.randint(1, 12)] = b""
    return bytes(z)
def cases(R, n):
    for _ in range(n):
        k = {"D": 0, "O": 5, "C": 8, "S": 9}.get(ONLY, R.randint(0, 9)); w = R.choice([15, 15, 15, -15, 31, 47, 9, 10, 12, -9, -12, 25])
        pack = R.choice([15, 15, -15, 31, w if w < 32 else 15]); w = R.randint(-17, 49) if R.random() < .1 else R.choice([w, w, w, 0, 16, 32]); zdict = data(R)[-R.randint(1, 500):] if R.random() < .15 else b""
        z = broken(R, packed(R, pack, zdict)) if R.random() < .93 else R.randbytes(R.randint(0, 40))
        if k <= 3: yield f"D\t{R.choice([w, pack, pack, 0])}\t{z.hex()}"
        elif k <= 7:
            steps = []; left = len(z)
            while left > 0: p = R.choice([left, R.randint(1, 5), R.randint(1, max(1, left)), R.randint(0, 400)]); steps.append(f"{p}:{R.choice([0, 0, 1, R.randint(1, 50), R.randint(1, 5000)])}"); left -= p
            yield f"O\t{R.choice([w, pack, pack])}\t{zdict.hex()}\t{z.hex()}\t{','.join(steps)}\t{R.randint(0, 3)}"
        elif k == 8:
            d = data(R) if R.random() < .6 else (data(R) + data(R) + data(R))[:R.choice([250, 506, 512, 762, 1018, 1274, 1530, 3834, 7930]) * R.randint(1, 3) + R.randint(-3, 3)]; steps = [f"{R.randint(1, 4000)}:{R.choice([0, 0, 0, 1, 2, 3])}" for _ in range(R.randint(0, 12))]
            yield f"C\t{R.randint(-1, 9)}\t{R.choice([15, 9, 9, 10, 12, -15, -9, 31, 26, w])}\t{R.randint(1, 9)}\t{R.randint(0, 4)}\t{zdict.hex()}\t{d.hex()}\t{','.join(steps)}"
        else: yield f"S\t{R.choice([0, 1, R.randint(0, 2**32 - 1), R.randint(-2**31, 2**33)])}\t{data(R).hex()}"
def known(case, x, y):
    if case.startswith("C\t0\t"): return "level 0 may divide its data into other blocks (zlib.cyp says so)"
