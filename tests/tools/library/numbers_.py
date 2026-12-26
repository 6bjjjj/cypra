# int(), float(), round(), and format specs of every text and number
D = "0123456789"
def text(R):
    k = R.randint(0, 9); s = R.choice(["", "", "-", "+", "--", "+-"])
    if k <= 2: t = "".join(R.choice(D) for _ in range(R.choice([0, 1, 2, 5, 17, 18])))
    elif k == 3: t = "".join(R.choice(D + "_") for _ in range(R.randint(1, 10)))
    elif k == 4: t = R.choice(["0x", "0X", "0b", "0B", "0o", "0O", "0"]) + "".join(R.choice("0123456789abcdefABCDEF_") for _ in range(R.randint(0, 8)))
    elif k <= 7:
        t = "".join(R.choice(D) for _ in range(R.choice([0, 1, 3, 17, 25, 40]))) + R.choice(["", ".", "."]) + "".join(R.choice(D) for _ in range(R.choice([0, 1, 3, 17, 25])))
        if R.random() < .6: t += R.choice("eE") + R.choice(["", "-", "+"]) + "".join(R.choice(D) for _ in range(R.choice([0, 1, 2, 3, 3, 5])))
    elif k == 8: t = R.choice(["nan", "NaN", "inf", "Infinity", "iNf", "infinit", "nane", "1e", "e5", ".", "1.2.3", "٣٤", "１２", "1 2", "0x1p3", "1_000.5", "1__0", "_1", "1_", "1e1_0", "1._5", "½", "٣.٥", "\u00a07\u2003"])
    else: t = "".join(R.choice(D + ".eE+-_ xXnaif\u0660é") for _ in range(R.randint(0, 9)))
    if R.random() < .15: t = R.choice([" ", "\t", "  ", "\x0b", "\u00a0", "\x1c", "\u200b"]) + t
    if R.random() < .15: t += R.choice([" ", "\t", "\x0c", "\u3000", "\x00", "\x85"])
    return s + t
def number(R):
    k = R.randint(0, 7)
    return (R.choice([0.0, -0.0, 1.0, 0.1, 1e16, 1e15, 123456789.0, 1e22, 1e23, 5e-324, 1.7976931348623157e308, 2.5, 0.5, 1.5, 1e-5, 1e-4, 9.995, 0.045, 1e100]) * R.choice([1, -1]) if k == 0 else R.uniform(-10, 10) if k == 1 else R.uniform(-1e6, 1e6) if k == 2 else
            round(R.uniform(-1000, 1000), R.randint(0, 4)) if k == 3 else R.uniform(-1, 1) * 10.0 ** R.randint(-300, 300) if k == 4 else float(R.randint(-10**17, 10**17)) if k == 5 else R.randint(-1000, 1000) / 8 if k == 6 else R.choice([float("inf"), float("-inf"), float("nan")]))
def spec(R, kinds):
    f = (R.choice(["", "", "*", "é", "0", "<", " "]) + R.choice("<>^=")) if R.random() < .4 else ""
    return f + R.choice(["", "", "", "+", "-", " "]) + R.choice(["", "", "", "#"]) + R.choice(["", "", "0"]) + R.choice(["", "", str(R.randint(1, 30))]) + R.choice(["", "", "", ",", "_"]) + (f".{R.choice([0, 1, 2, 3, 5, 10, 17, 20, 30])}" if R.random() < .5 else "") + R.choice(kinds)
def cases(R, n):
    for _ in range(n):
        k = R.randint(0, 6)
        if k == 0: yield f"I\t{text(R)!r}\t{R.choice([10, 10, 0, 0, 2, 8, 16, 36, 3, 1, 37, -1])}"
        elif k <= 2: yield f"F\t{text(R)!r}"
        elif k == 3: yield f"f\t{number(R)!r}\t{spec(R, ['', '', 'f', 'F', 'e', 'E', 'g', 'G', '%', 'd', 'x', 's', 'n'])!r}"
        elif k == 4: yield f"i\t{R.choice([0, 1, -1, 7, 255, 10**6, -10**9, 2**62, -2**63, 2**63 - 1, R.randint(-10**6, 10**6)])}\t{spec(R, ['', '', 'd', 'x', 'X', 'b', 'o', 'c', 'e', 'f', 'g', '%', 's', 'n'])!r}"
        elif k == 5: yield f"s\t{R.choice(['', 'a', 'abc', 'é٣x', 'long text here'])!r}\t{spec(R, ['', '', 's', 'd'])!r}"
        else: yield f"r\t{number(R)!r}\t{R.randint(-5, 18)}"
def known(case, x, y):
    if case[0] == "I" and "does not fit in 64 bits" in y and len(x.split()[0].lstrip("-")) >= 19 and abs(int(x.split()[0])) >= 2**63: return "int has 64 bits and raises beyond them"
