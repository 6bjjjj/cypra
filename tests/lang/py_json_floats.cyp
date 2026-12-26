# Numbers of a JSON text are the floats that Python reads, to the last bit
import json, random
random.seed(11)
bad = 0
for k in range(60000):
    n = random.randrange(1, 20)
    digits = "".join([random.choice("0123456789") for _ in range(n)])
    point = random.randrange(0, n + 1)
    whole = digits[:point].lstrip("0") or "0"
    t = whole + ("." + digits[point:] if point < n else ".0")
    if k % 5 == 0: t += random.choice(["e", "E", "e+", "e-", "E-"]) + str(random.randrange(0, 40))
    if k % 3 == 0: t = "-" + t
    x = json.loads("[" + t + "]")[0]
    y = float(t)
    if float(x) != y or repr(float(x)) != repr(y): bad += 1
print(bad)
for t in ["0.1", "-0.0", "0.0", "123456789012345.0", "1234567890123456.0", "9007199254740993.0", "0.000000000000000000001", "1e22", "1e23", "1.5e-22", "0.12345678901234567", "4.35", "2.675", "1E400", "-1E400", "5e-324", "2e-324"]: print(t, repr(float(json.loads(t))))
