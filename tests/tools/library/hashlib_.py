import hashlib
WAYS = [{"CYPRA_CPU": c} for c in ("basic", "basic+sha", "v2+clmul", "v3", "v3+clmul", "v3+sha")]
PLAIN = ["md5", "sha1", "sha224", "sha256", "sha384", "sha512", "sha3_224", "sha3_256", "sha3_384", "sha3_512", "blake2b", "blake2s", "sha512_224", "sha512_256"]
NAMES = PLAIN + ["SHA256", "Sha-256", "SHA2-256", "sha2-512/256", "SHA3-256", "SHA3_256", "BLAKE2b", "blake2b512", "BLAKE2S256", "sha-1", "SHA-1", "sha", "sha9", "", "md4x", "sha 256", "MD5", "sha512-224", "sha-512/224", "SHAKE128", "Shake-256", "sha3-512", "sha-3-256", "SHA-384", "sha2_256", "blake2b-512"]
def size(R): return R.choice([R.randint(0, 20), R.randint(0, 300), R.choice([55, 56, 63, 64, 65, 111, 112, 119, 120, 127, 128, 129, 135, 136, 137, 143, 144, 167, 168, 191, 192, 255, 256, 257, 272, 336, 384, 512]) + R.randint(-1, 1), R.randint(0, 3000), R.randint(0, 20000)])
def cases(R, n):
    for _ in range(n):
        k = R.randint(0, 11); d = R.randbytes(size(R)) if R.random() < .9 else bytes([R.randint(0, 255)]) * size(R)
        steps = ",".join(str(R.choice([R.randint(0, 5), R.randint(0, 140), R.randint(0, 5000), 64, 128, 136])) for _ in range(R.choice([0, 0, 1, 2, 5, 30])))
        if k <= 5: yield f"H\t{R.choice(PLAIN)}\t{d.hex()}\t{steps}"
        elif k == 6: yield f"S\t{R.choice(['shake_128', 'shake_256'])}\t{d.hex()}\t{steps}\t{R.choice([0, 1, 7, 32, 136, 167, 168, 169, 272, R.randint(0, 1000), -2])}"
        elif k <= 8:
            b = R.random() < .5; m = 64 if b else 32; odd = R.random() < .15
            num = lambda lo, hi: R.choice([lo, hi, R.randint(lo, hi)]) + (R.choice([-1, 1, 0]) if odd else 0)
            txt = lambda most: R.randbytes(R.choice([0, 0, most, R.randint(0, most)]) + (R.randint(0, 1) if odd else 0)).hex()
            yield f"{'B' if b else 'b'}\t{d.hex()}\t{steps}\t{num(1, m)}\t{txt(m)}\t{txt(m // 4)}\t{txt(m // 4)}\t{num(0, 255)}\t{num(1, 255)}\t{num(0, 2**32 - 1)}\t{num(0, 2**62 if b else 2**48 - 1)}\t{num(0, 255)}\t{num(0, m)}\t{R.randint(0, 1)}"
        elif k == 9: yield f"P\t{R.choice(PLAIN + ['SHA-256', 'nope'])}\t{R.randbytes(R.choice([0, 5, 64, 65, 128, 129, R.randint(0, 200)])).hex()}\t{R.randbytes(R.randint(0, 70)).hex()}\t{R.choice([1, 1, 2, 3, R.randint(1, 40), 0, -1])}\t{R.choice(['', '', 1, 20, 32, 33, 64, 65, R.randint(1, 300), 0, -3])}"
        elif k == 10: yield f"N\t{R.choice(NAMES)}\t{d.hex()}"
        else: yield f"C\t{d.hex()}\t{R.choice([0, 1, R.randint(0, 2**32 - 1), R.randint(-2**33, 2**33)])}\t{steps}"
def known(case, x, y):
    # (it converts leaf_size before it looks at the other parameters)
    if x == "OverflowError Python int too large to convert to C unsigned long" and y.startswith(("OverflowError leaf_size", "ValueError")): return "leaf_size beyond 32 bits: words and order are those of CPython on Linux"
