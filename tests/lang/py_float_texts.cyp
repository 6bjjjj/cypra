# float() of texts and bytes of every length, also with something else between or behind the digits
state = 5
def rand(n: int) -> int:
    global state
    state = (state * 1103515245 + 12345) % 2147483648
    return state // 65536 % n
def digits(n: int) -> str: return "".join([str(rand(10)) for _ in range(n)])
def show(s: str) -> str:
    try: return repr(float(s))
    except ValueError as e: return str(e)
def of_bytes(s: str) -> str:
    try: return repr(float(s.encode()))
    except ValueError: return "wrong"
for a in range(0, 23):
    out = []
    for b in range(0, 23):
        s = digits(a) + "." + digits(b)
        if (a * b) % 5 == 1: s = "-" + s
        if (a + b) % 7 == 2: s += ["e5", "e-30", "E+12", "e0", "e-320", "e300", "e"][rand(7)]
        if (a + b) % 11 == 3: s = s[:rand(len(s))] + ["_", " ", "x", "e", "-", "."][rand(6)] + s[rand(len(s)):]
        t = show(s)
        if of_bytes(s) != (t if "could" not in t else "wrong"): out.append("DIFFERENT " + s)
        out.append(t)
    print(*out)
# the nearest float to m * 10 ** k
def scaled(m: int, k: int) -> str:
    x = float(f"{m}e{k}")
    y = float(str(m) + "E" + str(k))
    return repr(x) if x == y else f"DIFFERENT {m} {k} {x} {y}"
for m in [0, 1, -1, 5, 123, 9007199254740991, 9007199254740993, -9007199254740993, 17976931348623157, 49, 24703282292062327, 9223372036854775807, -9223372036854775807 - 1]:
    print(*[scaled(m, k) for k in [0, 1, -1, 22, 23, -22, -23, 55, 56, 291, 292, 293, 308, 309, -307, -308, -323, -324, -325, -340, -345, 5000, -5000, 9223372036854775807]])
for n in range(3000):
    m, k = int(digits(1 + n % 18)), rand(700) - 350
    if "DIFFERENT" in scaled(m, k): print(m, k)
for n in range(1, 26): print(show(digits(n)), show("0" * n + "1.5"), show("0." + "0" * n + "12345678"), show("9" * n), show("1" + "0" * n + ".5"))
print([show(s) for s in ["", " ", ".", "1.", ".5", " 12.5 ", "1234567 ", "12345678 1", "1__0", "_10", "10_", "1_000_000.5", "0x10", "infinity", "-nan", "+1.25", "--1", "12345678.", "1234567.", "123456.7e", "1.7976931348623157e308", "4.9e-324", "2.2250738585072011e-308"]])
