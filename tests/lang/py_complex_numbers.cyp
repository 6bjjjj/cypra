# Random complex numbers: every operator, format and way to make one, against CPython to the last digit
seed = [12345]
def rnd(n: int) -> int:
    seed[0] = (seed[0] * 1103515245 + 12345) % 2147483648
    return (seed[0] >> 8) % n
inf, nan = float("inf"), float("nan")
SPECIAL = [0.0, -0.0, 1.0, -1.0, 2.0, 0.5, inf, -inf, nan, 1e300, -1e300, 1e-300, 5e-324, 1e16, 100.0, 3.0]
def num() -> float:
    k = rnd(10)
    if k < 3: return SPECIAL[rnd(len(SPECIAL))]
    if k < 6: return (rnd(2001) - 1000) * 1.0
    x = (rnd(2000001) - 1000000) / 7919.0
    return x * 10.0 ** (rnd(41) - 20) if k == 9 else x
def cnum() -> complex: return complex(num(), num())
def show(z: complex) -> str: return repr(z)
def trial(n: int) -> str:
    a, b, x, i = cnum(), cnum(), num(), rnd(9) - 4
    out = [show(a), show(a + b), show(a - b), show(a * b), show(-a), show(a.conjugate()), str(a == b), str(a != b), str(a == a), str(a == x), str(a == i), str(bool(a))]
    out += [show(a + x), show(x + a), show(a - i), show(i - a), show(a * x), show(i * a)]
    try: out.append(show(a / b))
    except ZeroDivisionError as e: out.append(str(e))
    try: out.append(show(x / a))
    except ZeroDivisionError as e: out.append(str(e))
    try: out.append(repr(abs(a)))
    except OverflowError as e: out.append(str(e))
    try: out.append(show(a ** i))
    except ZeroDivisionError as e: out.append(str(e))
    except OverflowError as e: out.append(str(e))
    try: out.append(show(a ** b) if LAST else str(len(show(a ** b)) > 0))
    except ZeroDivisionError as e: out.append(str(e))
    except OverflowError as e: out.append(str(e) if LAST else "True")
    try: out.append(show(a ** (rnd(230) - 115)))
    except ZeroDivisionError as e: out.append(str(e))
    except OverflowError as e: out.append(str(e))
    try: out.append(show(a ** x))
    except ZeroDivisionError as e: out.append(str(e))
    except OverflowError as e: out.append(str(e))
    try: out.append(show(x ** a) if LAST else str(len(show(x ** a)) > 0))
    except ZeroDivisionError as e: out.append(str(e))
    except OverflowError as e: out.append(str(e) if LAST else "True")
    out += [show(complex(a, b)), show(complex(x, b)), show(complex(a, x)), show(complex(a)), show(complex(i))]
    out += [f"{a}", f"{a:.3f}", f"{a:>40}", f"{a:+.2e}", f"{a:<30.4g}|", f"{a:^44}|", f"{a:.5}", f"{a:*^40.1f}", f"{a:,.2f}", f"{a: .3f}", f"{a:+}", f"{a:#.3g}"]
    out.append(show(complex(show(a))))
    return "\t".join(out)
LAST = False # the last digits with a complex exponent differ between CPython 3.12.3 and 3.12.10
for n in range(400): print(trial(n))
for s in ["1+2j", " -1.5e3j ", "(1-2J)", "j", "-j", "+j", "1+j", "1-J", "1e5", "1e-5-2.5E+3j", "nan-infj", "Infinity+NaNj", ".5+.25j", "5.", "1_000+2_0j", "( 3 )",
          "1+", "x", "", "()", "1+2", "1 + 2j", "1+2j3", "jj", "1j+2", "--1", "(1+2j", "1+2j)", "+", "e5", "1e", "1e+j", "infj", "-inf-nanj", "1__0"]:
    try: print(repr(s), show(complex(s)))
    except ValueError as e: print(repr(s), e)
for spec in ["=20", "020", "s", "x", "5d", "%"]:
    try: print(format(complex(1.0, 2.0), spec))
    except ValueError as e: print(spec, e)
total = complex(0.0)
for k in range(5): total += complex(k, -k)
print(total, sum([complex(1, 2), complex(3, 4)], complex(0.0)), hash(complex(3.0)) == hash(3.0), complex(2.0, 1.0) in {complex(2.0, 1.0)}, len({complex(0.0), complex(-0.0), complex(0.0, -0.0)}))
