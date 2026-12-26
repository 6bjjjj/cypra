from fractions import Fraction, fraction
from bigint import BigInt, big

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

test "construction and text":
    assert repr(Fraction(6, -4)) == "Fraction(-3, 2)" and str(Fraction(6, -4)) == "-3/2" and str(Fraction(4, 2)) == "2" and str([Fraction(0, 5)]) == "[Fraction(0, 1)]"
    assert err(lambda: Fraction(3, 0)) == "ZeroDivisionError: Fraction(3, 0)" and Fraction(-9223372036854775807 - 1, -9223372036854775807 - 1) == 1
    assert [str(fraction(s)) for s in ["3/7", " -14/21 ", "1.25", "-.5", "7", "2e-3", "1.5E2", "+0.0", "1_000/3", "10/1", "1 / 3", "1.", "1.e2", "1_0.2_5"]] == ["3/7", "-2/3", "5/4", "-1/2", "7", "1/500", "150", "0", "1000/3", "10", "1/3", "1", "100", "41/4"]
    for bad in ["", "/", "3/", "/3", "1.2.3", "a", "1/2/3", "1e", "- 1", "1/-3", ".", "e5", "0x10", "1__0", "1_", "1_.5", "1._5", "1.5_", "1e 5", "1 e5"]:
        assert err(lambda: fraction(bad)) == f"ValueError: Invalid literal for Fraction: {bad!r}"
    assert err(lambda: fraction("5/0")) == "ZeroDivisionError: Fraction(5, 0)"
    assert fraction(0.5) == Fraction(1, 2) and repr(fraction(0.1)) == "Fraction(3602879701896397, 36028797018963968)" and fraction(-3.0) == -3 and fraction(1e300) == big(1e300) and fraction(5e-324) == fraction(1, big(2) ** 1074)
    assert err(lambda: fraction(float("nan"))) == "ValueError: cannot convert NaN to integer ratio" and err(lambda: fraction(float("inf"))) == "OverflowError: cannot convert Infinity to integer ratio"
    assert fraction(big(10) ** 30, big(10) ** 29 * 4) == Fraction(5, 2) and fraction(Fraction(1, 2), 3) == Fraction(1, 6) and fraction("1/3", 0.5) == Fraction(2, 3)

test "arithmetic":
    a = Fraction(1, 3)
    b = Fraction(-5, 6)
    assert a + b == Fraction(-1, 2) and a - b == Fraction(7, 6) and a * b == Fraction(-5, 18) and a / b == Fraction(-2, 5) and a // b == -1 and a % b == Fraction(-1, 2)
    assert a + 1 == Fraction(4, 3) and 1 + a == Fraction(4, 3) and 1 - a == Fraction(2, 3) and 2 * a == Fraction(2, 3) and 1 / a == 3 and 7 // a == 21 and 1 % Fraction(2, 7) == Fraction(1, 7)
    assert a ** 3 == Fraction(1, 27) and b ** -3 == Fraction(-216, 125) and b ** 0 == 1 and -a == Fraction(-1, 3) and abs(b) == Fraction(5, 6)
    assert a + 0.5 == 1 / 3 + 0.5 and 0.5 / a == 1.5 and a * 3.0 == 1.0
    assert err(lambda: a / 0) == "ZeroDivisionError: Fraction(1, 0)" and err(lambda: Fraction(0) ** -1) == "ZeroDivisionError: Fraction(1, 0)" and err(lambda: a // 0).startswith("ZeroDivisionError")
    h = Fraction(0)
    for i in range(1, 61): h = h + Fraction(1, i)
    assert str(h) == "15117092380124150817026911/3230237388259077233637600"
    assert sum([Fraction(1, 2), Fraction(1, 3)], Fraction(0)) == Fraction(5, 6)

test "comparison and hashing":
    xs = [Fraction(1, 2), Fraction(1, 3), Fraction(-1, 2), Fraction(2, 5)]
    assert str(sorted(xs)) == "[Fraction(-1, 2), Fraction(1, 3), Fraction(2, 5), Fraction(1, 2)]" and max(xs) == Fraction(1, 2)
    assert Fraction(1, 2) > Fraction(1, 3) and Fraction(1, 2) <= 1 and Fraction(1, 2) == 0.5 and Fraction(1, 10) != 0.1 and Fraction(1, 10) < 0.1 and not Fraction(0) and Fraction(7, 2) >= Fraction(7, 2)
    d = {Fraction(1, 2): "half"}
    assert d[Fraction(2, 4)] == "half" and Fraction(1, 3) not in d

test "rounding and conversion":
    x = Fraction(-7, 2)
    assert x.floor() == -4 and x.ceil() == -3 and x.trunc() == -3 and x.round() == -4 and Fraction(5, 2).round() == 2 and Fraction(8, 3).round() == 3 and int(x) == -3
    assert float(Fraction(1, 3)) == 1 / 3 and float(fraction(big(10) ** 400, big(10) ** 399 * 3)) == 10 / 3
    assert Fraction(22, 7).round_to(3) == Fraction(3143, 1000) and Fraction(12345).round_to(-2) == 12300 and Fraction(5, 2).round_to(0) == 2
    pi = fraction(3.141592653589793)
    assert pi.limit_denominator(1000) == Fraction(355, 113) and pi.limit_denominator(10) == Fraction(22, 7) and fraction("0.333333333").limit_denominator() == Fraction(1, 3)
    assert fraction(-0.7853981633974483).limit_denominator(100) == Fraction(-11, 14) and pi.limit_denominator(1) == 3 and Fraction(4, 2).is_integer() and err(lambda: pi.limit_denominator(0)).startswith("ValueError")
    n, d = Fraction(3, 4).as_integer_ratio()
    assert n == 3 and d == 4

# Numbers from a small generator; the checksum was computed with Python's Fraction.
test "random operations agree with Python":
    x = 1
    total = Fraction(1, 7)
    h = big(0)
    for i in range(3000):
        x = (x * 1103515245 + 12345) % 2147483648
        a = Fraction((x >> 7) % 2001 - 1000, (x >> 11) % 97 + 1)
        op = (x >> 20) % 5
        if op == 0: total = total + a
        elif op == 1: total = total - a
        elif op == 2: total = total * a
        elif op == 3 and a != 0: total = total / a
        elif op == 4 and a != 0: total = total % a + total // a
        if i % 23 == 0: total = total.limit_denominator(100000)
        if not total: total = Fraction(3, 5)
        h = (h * 31 + total.numerator * 7 + total.denominator) % 1000000007
    assert h == 155174496

test "format":
    x = Fraction(22, 7)
    assert f"{x:.3f}|{x:>8}|{x:8}|{x}" == "3.143|    22/7|22/7    |22/7"
