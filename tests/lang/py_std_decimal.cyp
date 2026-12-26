from decimal import Decimal, getcontext, localcontext, ROUND_HALF_UP, ROUND_DOWN, ROUND_UP, ROUND_CEILING, ROUND_FLOOR, ROUND_HALF_DOWN, ROUND_05UP, InvalidOperation, DivisionByZero
print(Decimal("0.1") + Decimal("0.2"), Decimal(1) / 3, Decimal(1) / Decimal(7), Decimal("1.20") * 3, Decimal(10) - Decimal("0.001"), 2 / Decimal(8), 5 - Decimal("1.5"), 3 * Decimal("1.1"))
print((Decimal("7.325") * 2).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP), Decimal("2.675").quantize(Decimal("0.01")), Decimal("1234.5").quantize(Decimal("1")), Decimal("19.99").quantize(Decimal("1"), ROUND_DOWN))
for m in [ROUND_HALF_UP, ROUND_DOWN, ROUND_UP, ROUND_CEILING, ROUND_FLOOR, ROUND_HALF_DOWN, ROUND_05UP, "ROUND_HALF_EVEN"]:
    print(m, [str(Decimal(s).quantize(Decimal("1"), rounding=m)) for s in ["1.5", "2.5", "-1.5", "-2.5", "1.1", "-1.1", "5.01", "0.5"]])
print(repr(Decimal("1E+3")), Decimal("1E+3"), Decimal("1.0e-10"), Decimal("0.000001"), Decimal("0.0000001"), Decimal("-0"), Decimal("123E2"), Decimal("1e5").normalize(), Decimal("120.00").normalize(), Decimal("0E-5"), Decimal("  12_3.4 "), Decimal("1E+3").to_eng_string(), Decimal("1E+4").to_eng_string())
print(Decimal(0.1), Decimal(1.5), Decimal(-2.25), Decimal((1, (1, 2, 3), -2)), Decimal(True), Decimal("NaN"), Decimal("-Infinity"), Decimal("inf") > 5)
print(Decimal(7) // Decimal(2), Decimal(-7) // 2, Decimal(-7) % 2, Decimal("7.5") % 2, divmod(Decimal("17.5"), 5), Decimal(2) ** 10, Decimal(2) ** -2, Decimal("1.1") ** 5, Decimal(2) ** Decimal("0.5"), Decimal("1.5") ** Decimal("2.5"))
print(Decimal(2).sqrt(), Decimal(16).sqrt(), Decimal("0.0625").sqrt(), Decimal("1e100").sqrt(), Decimal(1).exp(), Decimal("-2.5").exp(), Decimal(2).ln(), Decimal("0.001").ln(), Decimal(1000).log10(), Decimal(2).log10(), Decimal("1.0000001").ln())
print(Decimal("1.10") == Decimal("1.1"), Decimal(1) < 2, Decimal("0.1") == 0.1, Decimal("0.5") == 0.5, Decimal(3) >= 3, hash(Decimal("1.0")) == hash(Decimal(1)), len({Decimal("1.0"), Decimal(1), Decimal("1.5")}), max(Decimal(1), Decimal(2)), sum([Decimal("0.1")] * 3), sorted([Decimal(3), Decimal(1), Decimal("2.5")]), -Decimal(5), +Decimal("1.0"), abs(Decimal("-3.2")), bool(Decimal(0)))
print(int(Decimal("12.9")), int(Decimal("-12.9")), float(Decimal("0.1")), round(Decimal("2.675"), 2), round(Decimal("1234.5"), -2), str(Decimal("3.14")), Decimal("3.14159").as_tuple(), Decimal("12.5").adjusted(), Decimal("0.25").as_integer_ratio())
for spec in ["", ".2f", "10.3f", "<10.1f", "^12", "+.1f", ",.2f", "015,.2f", ".3e", ".2E", "%", ".1%", "g", ".3g", "012.2f", "*^14.2f", " .0f", "e"]:
    print(f"{Decimal('1234567.891'):{spec}}|{Decimal('-0.045'):{spec}}|{Decimal('1E+7'):{spec}}")
getcontext().prec = 50
print(Decimal(1) / 7, Decimal(2).sqrt(), Decimal(1).exp())
getcontext().prec = 5
print(Decimal(1) / 3, Decimal("123456.789") + 0, Decimal("99999.6") + 0, Decimal(10) ** 20, Decimal("1e-30") + 1, Decimal("1.23456789"))
with localcontext() as c:
    c.prec = 10
    c.rounding = ROUND_UP
    print(Decimal(1) / 3, Decimal(2) / 3)
print(Decimal(2) / 3, getcontext().prec)
getcontext().prec = 28
for f in [lambda: Decimal(1) / 0, lambda: Decimal("abc"), lambda: Decimal(-1).sqrt(), lambda: Decimal(0) / 0, lambda: Decimal(-1).ln()]:
    try: print(f())
    except DivisionByZero as e: print("division by zero", isinstance(e, ZeroDivisionError))
    except InvalidOperation as e: print("invalid", isinstance(e, ArithmeticError))
price, rate = Decimal("19.99"), Decimal("0.0825")
total = (price * (1 + rate)).quantize(Decimal("0.01"), ROUND_HALF_UP)
print(f"total {total:>10} {total:,.3f}", total.is_signed(), total.is_finite(), Decimal("nan").is_nan(), Decimal(5).compare(Decimal(3)), Decimal(3).max(7), Decimal(3).min(7), Decimal(5).fma(2, 3), Decimal("10").remainder_near(3), Decimal("123").scaleb(2), Decimal("1.5").to_integral_value(), Decimal(8).copy_sign(Decimal(-1)))
# the same numbers in both languages
x = 12345
def nxt():
    global x
    x = (x * 1103515245 + 12345) % 2147483648
    return x
def num():
    d = str(nxt() * 1000003 + nxt())[: 1 + nxt() % 14]
    e = nxt() % 24 - 14
    return Decimal(("-" if nxt() % 2 else "") + d + "E" + str(e))
ops = 0
line = []
for i in range(400):
    a, b = num(), num()
    getcontext().prec = 1 + nxt() % 30
    getcontext().rounding = ["ROUND_HALF_EVEN", ROUND_HALF_UP, ROUND_DOWN, ROUND_UP, ROUND_CEILING, ROUND_FLOOR, ROUND_HALF_DOWN, ROUND_05UP][nxt() % 8]
    line.append(str(a + b)); line.append(str(a - b)); line.append(str(a * b))
    if b != 0:
        line.append(str(a / b))
        try: line.append(str(a // b) + "/" + str(a % b))
        except InvalidOperation: line.append("impossible")
    if a > 0 and i % 4 == 0:
        line.append(str(a.sqrt())); line.append(str(a.ln())); line.append(str(a.log10()))
        if a < 200: line.append(str(a.exp())); line.append(str(a ** (nxt() % 7))); line.append(str(a ** Decimal("0.3")))
    line.append(str(a < b) + str(a == b)); line.append(f"{a:.3f} {a:.4e} {a:,}")
    line.append(str(a.normalize()))
for i in range(0, len(line), 6): print(" ".join(line[i:i + 6]))
