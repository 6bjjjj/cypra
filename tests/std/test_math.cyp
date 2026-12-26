import math

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"
def near(a: float, b: float, eps: float = 1e-14) -> bool: return abs(a - b) <= eps * max(abs(a), abs(b), 1e-300)

none: list[int] = []

test "floor, ceil, trunc":
    xs = [3.5, -1.25, 0.0, 2.0, 0.001, -7.75]
    assert [math.floor(x) for x in xs] == [3, -2, 0, 2, 0, -8] and [math.ceil(x) for x in xs] == [4, -1, 0, 2, 1, -7] and [math.trunc(x) for x in xs] == [3, -1, 0, 2, 0, -7]
    assert math.floor(2 ** 62 + 1) == 2 ** 62 + 1 and math.ceil(-3) == -3 and math.trunc(7) == 7 and math.floor(f32(2.5)) == 2
    assert err(lambda: math.floor(math.inf)).startswith("OverflowError") and err(lambda: math.ceil(math.nan)).startswith("ValueError")

test "integers":
    assert math.gcd(12, 18) == 6 and math.gcd(12, 18, 27) == 3 and math.gcd() == 0 and math.gcd(-5) == 5 and math.gcd(0, 7) == 7
    assert math.lcm(4, 6) == 12 and math.lcm(2, 3, 4, 5) == 60 and math.lcm() == 1 and math.lcm(0, 3) == 0 and math.lcm(-4, 6) == 12
    assert math.comb(10, 3) == 120 and math.comb(60, 30) == 118264581564861424 and math.comb(3, 5) == 0
    assert math.perm(5) == 120 and math.perm(5, 2) == 20 and math.perm(2, 5) == 0 and math.factorial(20) == 2432902008176640000 and math.factorial(0) == 1
    assert math.isqrt(10 ** 18) == 10 ** 9 and math.isqrt(24) == 4 and math.isqrt(0) == 0 and math.isqrt(9223372036854775807) == 3037000499
    assert err(lambda: math.comb(-1, 2)) == "ValueError: n must be a non-negative integer" and err(lambda: math.perm(5, -2)) == "ValueError: k must be a non-negative integer"
    assert err(lambda: math.factorial(-1)).startswith("ValueError") and err(lambda: math.factorial(21)).startswith("OverflowError") and err(lambda: math.isqrt(-1)).startswith("ValueError")

test "sums and products":
    assert math.prod([1, 2, 3]) == 6 and math.prod([1.5, 2.0]) == 3.0 and math.prod(none) == 1 and math.prod(range(1, 11)) == 3628800
    assert math.prod((x + 1 for x in range(4)), start=2) == 48 and math.prod([2, 3], start=0.5) == 3.0
    assert math.sumprod([1, 2, 3], [4, 5, 6]) == 32 and math.sumprod([0.5], [3]) == 1.5 and err(lambda: math.sumprod([1], none)) == "ValueError: Inputs are not the same length"
    assert math.fsum([0.1] * 10) == 1.0 and math.fsum([1e100, 1.0, -1e100]) == 1.0 and math.fsum(none) == 0.0 and math.fsum([1, 2, 3]) == 6.0 and math.fsum([1e16, 1.0, 1e-16]) == 10000000000000002.0
    assert math.fsum([1.0, math.inf]) == math.inf and math.isnan(math.fsum([math.nan, 1.0])) and err(lambda: math.fsum([1e308, 1e308])) == "OverflowError: intermediate overflow in fsum"
    assert math.dist((1, 2), (4, 6)) == 5.0 and math.dist([1.0, 2.0, 3.0], [1.0, 2.0, 5.5]) == 2.5 and err(lambda: math.dist([1, 2], [1, 2, 3])).startswith("ValueError: both points")
    assert math.hypot(3, 4) == 5.0 and math.hypot(1, 2, 2) == 3.0 and math.hypot(-5) == 5.0 and math.hypot() == 0.0

test "parts of a float":
    assert math.fmod(-7, 3) == -1.0 and math.fmod(7, -3) == 1.0 and math.remainder(7, 4) == -1.0 and math.remainder(5, 2) == 1.0
    assert err(lambda: math.fmod(1, 0)) == "ValueError: math domain error" and err(lambda: math.remainder(math.inf, 2)) == "ValueError: math domain error"
    assert math.modf(3.25) == (0.25, 3.0) and math.modf(-3.25) == (-0.25, -3.0) and math.modf(math.inf) == (0.0, math.inf) and str(math.modf(-0.0)) == "(-0.0, -0.0)"
    assert [math.frexp(x) for x in [1.0, 10.0, -0.1, 0.0]] == [(0.5, 1), (0.625, 4), (-0.8, -3), (0.0, 0)]
    assert math.frexp(5e-324) == (0.5, -1073) and math.frexp(1.7976931348623157e308) == (0.9999999999999999, 1024) and math.frexp(math.inf) == (math.inf, 0)
    assert math.ldexp(0.625, 4) == 10.0 and math.ldexp(1.0, -1074) == 5e-324 and math.ldexp(5.0, -99999999999) == 0.0 and math.ldexp(0.0, 9999) == 0.0
    assert err(lambda: math.ldexp(1.0, 5000)) == "OverflowError: math range error"
    assert math.ulp(1.0) == 2.220446049250313e-16 and math.ulp(0.0) == 5e-324 and math.ulp(1.7976931348623157e308) == 1.99584030953472e+292 and math.ulp(-2.0) == math.ulp(2.0)
    assert math.nextafter(1.0, 2.0) == 1.0000000000000002 and math.nextafter(0.0, -1.0) == -5e-324 and math.copysign(3, -0.0) == -3.0

test "powers, logarithms, special functions":
    assert math.pow(2, 10) == 1024.0 and math.pow(2, -1) == 0.5 and math.pow(0, 0) == 1.0 and math.pow(-2, 3) == -8.0 and math.pow(math.inf, -1) == 0.0 and math.exp2(5) == 32.0
    assert err(lambda: math.pow(-8, 1 / 3)) == "ValueError: math domain error" and err(lambda: math.pow(0, -1)) == "ValueError: math domain error" and err(lambda: math.pow(10, 400)) == "OverflowError: math range error"
    assert near(math.log(8, 2), 3.0) and math.log2(8) == 3.0 and near(math.log10(1000), 3.0) and err(lambda: math.log(0)).startswith("ValueError")
    assert near(math.gamma(0.5), math.sqrt(math.pi)) and math.gamma(5) == 24.0 and near(math.gamma(-0.5), -3.544907701811032, 1e-13) and near(math.lgamma(100), 359.1342053695754)
    assert err(lambda: math.gamma(0)) == "ValueError: math domain error" and err(lambda: math.gamma(-1)) == "ValueError: math domain error" and err(lambda: math.gamma(200)) == "OverflowError: math range error"
    assert near(math.erf(0.5), 0.5204998778130465) and near(math.erfc(2.0), 0.004677734981047266, 1e-13)
    assert near(math.asinh(1), 0.881373587019543) and near(math.acosh(2), 1.3169578969248166) and near(math.atanh(0.5), 0.5493061443340549)
    assert math.isclose(1, 1 + 1e-10) and not math.isclose(1, 1.1) and not math.isclose(0, 1e-10) and math.isclose(0, 1e-10, abs_tol=1e-9)
