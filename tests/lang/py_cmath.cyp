# cmath against CPython, to the last digit
import cmath, math
seed = [777]
def rnd(n: int) -> int:
    seed[0] = (seed[0] * 1103515245 + 12345) % 2147483648
    return (seed[0] >> 8) % n
SPECIAL = [0.0, -0.0, 1.0, -1.0, 2.0, 0.5, 1e300, -1e300, 1e-300, 5e-324, 1e16, 3.0, 1e-310, -700.0, 709.5, 1.5e308]
def num() -> float:
    k = rnd(12)
    if k < 2: return SPECIAL[rnd(len(SPECIAL))]
    if k < 4: return (rnd(41) - 20) * 1.0
    x = (rnd(2000001) - 1000000) / 279190.0
    return x * 10.0 ** (rnd(61) - 30) if k == 9 else x
def one(name: str, z: complex) -> complex:
    if name == "exp": return cmath.exp(z)
    if name == "log": return cmath.log(z)
    if name == "log10": return cmath.log10(z)
    if name == "sqrt": return cmath.sqrt(z)
    if name == "sin": return cmath.sin(z)
    if name == "cos": return cmath.cos(z)
    if name == "tan": return cmath.tan(z)
    if name == "sinh": return cmath.sinh(z)
    if name == "cosh": return cmath.cosh(z)
    if name == "tanh": return cmath.tanh(z)
    if name == "asin": return cmath.asin(z)
    if name == "acos": return cmath.acos(z)
    if name == "atan": return cmath.atan(z)
    if name == "asinh": return cmath.asinh(z)
    if name == "acosh": return cmath.acosh(z)
    return cmath.atanh(z)
NAMES = ["exp", "log", "log10", "sqrt", "sin", "cos", "tan", "sinh", "cosh", "tanh", "asin", "acos", "atan", "asinh", "acosh", "atanh"]
for n in range(400):
    z = complex(num(), num())
    out = [repr(z)]
    for name in NAMES:
        try: out.append(name + " " + repr(one(name, z)))
        except ValueError as e: out.append(name + " " + str(e))
        except OverflowError as e: out.append(name + " " + str(e))
    r, p = num(), num()
    if 0 < abs(z.imag) < 1e-300 or 0 < abs(z.real) < 1e-300: # some versions of CPython raise an exception when the angle is that small
        print("\t".join(out))
        continue
    try: out += [repr(cmath.phase(z)), repr(cmath.polar(z)), repr(cmath.rect(r, p)), str(cmath.isclose(z, z * (1 + 1e-10))), str(cmath.isclose(z, z + 1)), str(cmath.isfinite(z))]
    except OverflowError as e: out.append(str(e))
    print("\t".join(out))
print(cmath.sqrt(-1), cmath.exp(1j * cmath.pi), cmath.log(8, 2), cmath.sqrt(2), cmath.inf, cmath.infj, cmath.nanj, cmath.isnan(cmath.nanj), cmath.isinf(cmath.infj), cmath.phase(-1), cmath.tau == 2 * math.pi)
