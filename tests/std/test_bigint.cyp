from bigint import BigInt, big, gcd, lcm, isqrt, factorial
import bigint

def err(f) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "nothing raised"

LOW = -9223372036854775807 - 1

test "arithmetic across the word boundary":
    a = big("123456789012345678901234567890")
    assert str(a) == "123456789012345678901234567890" and a + 1 == big("123456789012345678901234567891") and 1 - a == -(a - 1) and 2 * a == a + a
    assert a // 7 == big("17636684144620811271604938270") and -a // 7 == big("-17636684144620811271604938270") and a % 97 == 52 and -a % 97 == 45 and a % -97 == -45 and 5 % a == 5 and -5 // a == -1
    top = BigInt(9223372036854775807)
    assert str(top + 1) == "9223372036854775808" and str(top * top) == "85070591730234615847396907784232501249" and str(-top - 2) == "-9223372036854775809"
    m = BigInt(LOW)
    assert str(-m) == "9223372036854775808" and -(-m) == m and (-(-m)).is_small() and str(m * -1) == "9223372036854775808" and str(m // -1) == "9223372036854775808" and m % -1 == 0 and abs(m) == -m
    assert (top + 1 - 1).is_small() and not (top + 1).is_small() and m - 1 + 1 == m and big(3) * 3 == 9 and big(0) * a == 0 and -big(0) == 0
    assert big(7) ** 0 == 1 and big(-3) ** 5 == -243 and big(2) ** 200 == big(1) << 200 and big(10) ** 30 == big("1" + "0" * 30) and big(-1) ** 1000001 == -1 and big(0) ** 0 == 1 and big(0) ** 5 == 0
    x = big(5)
    x += 10
    x *= x
    x -= 1
    x //= 2
    assert x == 112 and bool(x) and not big(0) and +x == 112 and sum([x, x, x], big(0)) == 336

test "comparison, sorting, hashing":
    a = big(10) ** 25
    assert a > 5 and a >= a and -a < -5 and a != a + 1 and a > a - 1 and big(3) < 4 and big(3) <= 3 and big(3) == 3 and not big(3) > 3 and -a < a and a - 1 < a
    xs = [a, big(3), -a, big(0), a + 1]
    assert str(sorted(xs)) == "[-10000000000000000000000000, 0, 3, 10000000000000000000000000, 10000000000000000000000001]" and max(xs) == a + 1 and min(xs) == -a
    d = {a: "big", big(1): "one"}
    assert d[big("10000000000000000000000000")] == "big" and d[big(2) - 1] == "one" and a + 1 not in d and len({a, a + 0, a - 1 + 1, big(4)}) == 2

test "bits and shifts":
    a = big("0xfedcba9876543210fedcba98", 16)
    assert (a & 0xFFFF).to_base(16) == "ba98" and (a | 7).hex() == "0xfedcba9876543210fedcba9f" and (a ^ a) == 0 and ~a == -a - 1 and (-a & 0xFF) == 0x68 and (-a | 1) == -a + 1 and (-a ^ -1) == a - 1
    assert (a << 13) >> 13 == a and a >> 200 == 0 and -a >> 200 == -1 and (a >> 64).hex() == "0xfedcba98" and (-a >> 5) == -((a + 31) >> 5) and big(1) << 63 == big("9223372036854775808") and big(-1) << 63 == LOW and big(0) << 1000 == 0
    assert a.bit_length() == 96 and big(0).bit_length() == 0 and big(-256).bit_length() == 9 and a.bit_count() == 52 and big(255).bin() == "0b11111111" and big(-8).oct() == "-0o10" and big(LOW).bit_length() == 64
    assert err(lambda: a << -1) == "ValueError: negative shift count" and err(lambda: a >> -1) == "ValueError: negative shift count"

test "text":
    assert big(" -1_000 ") == -1000 and big("+7") == 7 and big("zz", 36) == 1295 and big("0b101", 0) == 5 and big("-0o17", 8) == -15 and big("0xFF", 16) == 255 and big("0", 0) == 0 and big("0xf_f", 0) == 255
    for bad in ["", "-", "1__0", "_1", "1_", "12a", "0x10", "1 2", "--1", "é"]:
        assert err(lambda: big(bad)) == f"ValueError: invalid literal for int() with base 10: {bad!r}"
    assert err(lambda: big("12", 2)) == "ValueError: invalid literal for int() with base 2: '12'" and err(lambda: big("012", 0)).startswith("ValueError") and err(lambda: big("1", 1)) == "ValueError: int() base must be >= 2 and <= 36, or 0"
    a = big(3) ** 500 - 1
    for base in range(2, 37): assert big(a.to_base(base), base) == a and big((-a).to_base(base).upper(), base) == -a
    assert big(10) ** 5000 // 7 == big("142857" * 833 + "14") and str(big(10) ** 3000) == "1" + "0" * 3000 and big(35).to_base(36) == "z" and big(0).to_base(7) == "0" and f"{a % 1000}|{[big(5)]}" == "0|[5]"
    assert err(lambda: a.to_base(37)) == "ValueError: base must be >= 2 and <= 36"

test "floats and ints":
    assert big(1e30) == big("1000000000000000019884624838656") and big(-3.99) == -3 and big(2.0 ** 80) == big(1) << 80 and big(0.0) == 0
    assert float(big(10) ** 30) == 1e30 and float(big("9007199254740993") * 1024) == 9007199254740992.0 * 1024 and float(big("9007199254740993") * 1024 + 1) == 9007199254740994.0 * 1024 and float(-(big(2) ** 1023)) == -8.98846567431158e307
    assert err(lambda: float(big(2) ** 1024)) == "OverflowError: BigInt too large to convert to float" and err(lambda: float(big(2) ** 1024 - 1)).startswith("OverflowError") and err(lambda: big(float("nan"))) == "ValueError: cannot convert float NaN to integer" and err(lambda: big(float("inf"))).startswith("OverflowError")
    assert int(big(2) ** 62) == 1 << 62 and err(lambda: int(big(2) ** 63)) == "OverflowError: BigInt too large to convert to int"
    assert big(10) ** 400 / (big(10) ** 399 * 3) == 10 / 3 and big(1) / 3 == 1 / 3 and 7 / big(2) == 3.5 and big(1) / (big(10) ** 320) == 1e-320 and big(-5) / big(2) ** 1074 == -2.5e-323 and err(lambda: big(10) ** 400 / 3).startswith("OverflowError")

test "mixed with floats":
    a = big(10) ** 20
    assert a * 0.5 == 5e19 and 0.5 * a == 5e19 and a + 0.5 == 1e20 and 1.5 - big(1) == 0.5 and big(3) - 0.5 == 2.5 and big(3) / 0.5 == 6.0 and 1.5 / big(3) == 0.5
    assert a == 1e20 and a + 1 > 1e20 and a - 1 < 1e20 and big(2) < 2.5 and big(-2) > -2.5 and big(2) != 2.5 and big(3) >= 2.5 and big(-3) <= -2.5
    nan = float("nan")
    assert a < float("inf") and a > -float("inf") and not a < nan and not a > nan and not a == nan and a != nan
    assert 2 ** big(100) == big(1) << 100 and big(2) ** big(5) == 32

test "bytes":
    a = big("0x0102030405060708090a", 16)
    assert a.to_bytes(10) == [u8(i) for i in range(1, 11)] and a.to_bytes(12, "little")[:3] == [10, 9, 8] and BigInt.from_bytes(a.to_bytes(11)) == a and BigInt.from_bytes(a.to_bytes(10, "little"), "little") == a
    assert big(-2).to_bytes(3, signed=True) == [255, 255, 254] and BigInt.from_bytes(big(-2).to_bytes(9, signed=True), signed=True) == -2 and big(-128).to_bytes(1, signed=True) == [128] and big(0).to_bytes(0) == []
    assert err(lambda: a.to_bytes(9)) == "OverflowError: BigInt too big to convert" and err(lambda: big(-1).to_bytes(2)).startswith("OverflowError") and err(lambda: big(128).to_bytes(1, signed=True)).startswith("OverflowError") and err(lambda: big(-129).to_bytes(1, signed=True)).startswith("OverflowError") and err(lambda: a.to_bytes(9, "x")).startswith("ValueError")

test "number theory":
    a = big(2) ** 89 - 1
    b = big(2) ** 107 - 1
    assert gcd(a * 6 * b, b * 10) == b * 2 and gcd(0, -5) == 5 and gcd(a, b) == 1 and gcd(LOW, 0) == -big(LOW) and gcd(0, LOW) == -big(LOW) and lcm(a, 2) == a * 2 and lcm(4, 6) == 12 and lcm(0, a) == 0
    assert isqrt(b * b) == b and isqrt(b * b - 1) == b - 1 and isqrt(0) == 0 and isqrt(99) == 9 and err(lambda: isqrt(-1)) == "ValueError: isqrt() argument must be nonnegative"
    assert bigint.pow(3, a - 1, a) == 1 and bigint.pow(2, b, b) == 2 and bigint.pow(b, 5, a * 4) == b ** 5 % (a * 4) and bigint.pow(5, 3, -7) == -1 and bigint.pow(5, 0, 1) == 0 and bigint.pow(2, 10) == 1024
    assert pow(b, 5, a * 4) == b ** 5 % (a * 4) and pow(big(3), 200, 1000007) == 959082 and pow(big(3), -1, 7) == 5 and pow(big(2), 100) == big(1) << 100
    assert bigint.pow(b, -1, a) * b % a == 1 and bigint.pow(3, -2, 7) == 4 and err(lambda: bigint.pow(2, -1, 4)) == "ValueError: base is not invertible for the given modulus" and err(lambda: bigint.pow(2, 3, 0)) == "ValueError: pow() 3rd argument cannot be 0"
    q, r = bigint.divmod(-b, a)
    assert q * a + r == -b and 0 <= int(r > 0) and r < a and err(lambda: a // 0) == "ZeroDivisionError: integer division or modulo by zero" and err(lambda: a % 0).startswith("ZeroDivisionError") and err(lambda: a / 0) == "ZeroDivisionError: division by zero" and err(lambda: big(2) ** -1).startswith("ValueError")
    assert factorial(25) == big("15511210043330985984000000") and factorial(0) == 1 and err(lambda: factorial(-1)).startswith("ValueError")
    assert bigint.comb(100, 50) == big("100891344545564193334812497256") and bigint.comb(5, 7) == 0 and bigint.comb(5, 0) == 1 and bigint.perm(30, 20) == factorial(30) // factorial(10) and bigint.perm(3, 5) == 0 and bigint.perm(3, 0) == 1
    assert err(lambda: bigint.comb(-1, 2)).startswith("ValueError") and err(lambda: bigint.comb(3, -1)).startswith("ValueError")

test "large results":
    f = big(1)
    for i in range(1, 1001): f = f * i
    s = str(f)
    assert len(s) == 2568 and s[:40] == "4023872600770937735437024339230039857193" and s[1000:1040] == "8850627686296714667469756291123408243920"
    assert f == factorial(1000) and f // factorial(998) == 999000
    a, b = big(0), big(1)
    for _ in range(10000): a, b = b, a + b
    assert len(str(a)) == 2090 and str(a)[:30] == "336447648764317832666216120051" and a % 1000000007 == 271496360

# Splits that exercise every multiplication and division algorithm, checked with identities and modulo small primes.
test "identities on random operands":
    x = [u64(88172645463325252)]
    def limbs(n: int) -> BigInt:
        data: list[u8] = []
        style = x[0] % 3
        for i in range(n):
            x[0] ^= x[0] << 13
            x[0] ^= x[0] >> 7
            x[0] ^= x[0] << 17
            for k in range(4): data.append(255 if style == 0 and x[0] >> 40 & 3 != 0 else u8(x[0] >> 8 * k & 255))
        return BigInt.from_bytes(data)
    p = 2147483647
    for n in [1, 2, 3, 5, 6, 7, 20, 55, 56, 57, 113, 200, 300, 1000, 1900, 2050, 3500, 5000]:
        for m in [1, 2, 6, 40, 100, 230, 900, 4000]:
            a = limbs(n)
            b = limbs(m) + 1
            c = a * b
            assert c % p == int(a % p) * int(b % p) % p and c % 1000003 == int(a % 1000003) * int(b % 1000003) % 1000003
            assert c == b * a and c // b == a and (c + b - 1) // b == a and (c + b - 1) % b == b - 1 and (a + b) - b == a
            q, r = bigint.divmod(a, b)
            assert q * b + r == a and r >= 0 and r < b
            assert bigint.divmod(a << 200, b << 200) == (q, r << 200)
        a = limbs(n)
        assert big(str(a)) == a and big(a.to_base(7), 7) == a and (a + 1) ** 2 == a * a + 2 * a + 1

test "tasks may use big numbers":
    def fact(n: int) -> str: return str(factorial(n))
    t = spawn fact(300)
    assert t.join() == fact(300)

test "format":
    a = big("123456789012345678901234567890")
    assert f"{a:,}" == "123,456,789,012,345,678,901,234,567,890" and f"{-a:_}" == "-123_456_789_012_345_678_901_234_567_890" and f"{a}" == str(a)
    assert f"{a:>35}|" == "     123456789012345678901234567890|" and f"{a:35}|" == "     123456789012345678901234567890|" and f"{a:<32}|" == "123456789012345678901234567890  |" and f"{a:*^34}" == "**123456789012345678901234567890**"
    assert f"{big(255):x}" == "ff" and f"{big(255):#X}" == "0XFF" and f"{big(-255):#b}" == "-0b11111111" and f"{big(8):o}" == "10" and f"{big(65536):_x}" == "1_0000"
    assert f"{big(5):+}" == "+5" and f"{big(-5):05}" == "-0005" and f"{big(1234):012,}" == "0,000,001,234" and f"{big(5): }" == " 5" and f"{big(5):+06d}" == "+00005" and f"{big(5):0>4}" == "0005"
    assert f"{a:.3e}" == "1.235e+29" and f"{big(3):.2f}" == "3.00" and err(lambda: f"{a:,x}").startswith("ValueError") and err(lambda: f"{a:q}").startswith("ValueError")

test "carries through whole numbers":
    for n in [1, 31, 32, 33, 63, 64, 65, 127, 128, 129, 1791, 1792, 1793, 8000, 20000]:
        a = big(1) << n
        assert (a - 1) + 1 == a and (a - 1) * (a - 1) == (a << n) - (a << 1) + 1 and (a * a - 1) // (a - 1) == a + 1 and (a * a - 1) % (a + 1) == 0 and -(a - 1) % a == 1
        assert (a * a - 1) // a == a - 1 and (a * a - 1) % a == a - 1 and big(str(a * a - 1)) == a * a - 1
        t = str(big(10) ** n - 1)
        assert t == "9" * n and big(t) + 1 == big(10) ** n and str(big(10) ** n) == "1" + "0" * n
