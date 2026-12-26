def cases(R, n):
    for _ in range(n):
        d = R.randbytes(R.choice([0, 1, 2, 3, R.randint(0, 20), R.randint(0, 100)])); k = R.randint(0, 5)
        if k <= 2: yield f"H\t{d.hex()}\t{R.choice([':', '-', ' ', 'z', '::', '', 'é', '\x7f'])}\t{R.choice([1, 1, 2, 3, 4, 5, 8, 20, 0, -1, -2, -3, -4, -7, -100, 100, 2**40, -2**40])}"
        else:
            t = d.hex(); t = t.upper() if R.random() < .2 else t
            if R.random() < .5: t = "".join(c + (R.choice(["", "", " ", "  ", "\x0c", "\x0b"]) if i & 1 or R.random() < .03 else "") for i, c in enumerate(t))
            for _ in range(R.choice([0, 0, 0, 1, 2])): i = R.randint(0, len(t)); t = t[:i] + R.choice(["g", "é", "/", ":", "@", "`", "G", "0", "\x00", "٣", ""]) + t[i + R.randint(0, 1):]
            yield f"F\t{t}"
