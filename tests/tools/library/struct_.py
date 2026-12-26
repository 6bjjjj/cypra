import struct
def fmt(R):
    o = R.choice(["", "", "<", ">", "=", "!", "@"]); s = o
    for _ in range(R.choice([0, 1, 1, 2, 3, 6])): s += R.choice(["", "", "", "2", "0", "3", "10"]) + R.choice("bBhHiIlLqQfdexc?sp") + R.choice(["", "", " "])
    if R.random() < .06: i = R.randint(0, len(s)); s = s[:i] + R.choice(["z", "9", "<", "n", "N", "P", "é", "99999999999"]) + s[i:]
    return s
FORMATS = ['<bBhHiIlLqQ', '>bBhHiIlLqQ', '=iq', 'bi', '@bhiq', '<3s2xh', '10sB', '?c', '<efd', '>efd', '5p', '<0i', 'iii', '2h3B', 'cy', 'qb', '!HI', '<2q', 's', '0s', '3x', '<d', '<f', 'cx?']
def known(case, x, y):
    if 'does not fit in an int' in y: return 'int has 64 bits: a larger unsigned number raises'
def cases(R, n):
    for _ in range(n):
        f = fmt(R); k = R.randint(0, 3)
        try: size = struct.calcsize(f)
        except Exception: size = R.randint(0, 20)
        if k == 0: yield f"S\t{f}"
        elif k == 1:
            f = R.choice(FORMATS); size = struct.calcsize(f); yield f"U\t{f}\t{R.randbytes(max(0, min(size, 400) + R.choice([0, 0, 0, 0, 0, 1, -1]))).hex()}"
        else:
            c = R.choice("bBhHiIlLqQ"); o = R.choice(["", "<", ">", "="]); bits = {"b": 8, "h": 16, "i": 32, "l": 32 if o else 64, "q": 64}[c.lower()]
            lo, hi = (0, 2**bits - 1) if c.isupper() else (-2**(bits - 1), 2**(bits - 1) - 1)
            v = R.choice([lo, hi, lo - 1, hi + 1, R.randint(lo, hi), 0, -1, 1]); v = max(-2**63, min(2**63 - 1, v))
            yield f"P\t{o}{c}\t{v}" if k == 2 else f"F\t{R.choice(['', '<', '>'])}{R.choice('fde')}\t{R.choice([0.0, -0.0, 1.5, 1e300, 65504.0, 65519.9, 65520.0, 1e-8, 5.9e-8, 3.4028235e38, 3.4028236e38, 1e39, float('inf'), float('nan'), R.uniform(-1e5, 1e5), R.uniform(-1, 1) * 10.0**R.randint(-50, 45)])!r}"
