# Wrong values that tests/tools/public found when it called every public name of the library
import array, datetime, decimal, fractions, io, statistics, struct, uuid
def fails(f) -> str:
    try: f()
    except Exception as e: return type(e).__name__
    return "no exception"
# slice: one argument is the stop, and indices() gives start, stop and step for range()
print(slice(4), slice(1, 4), slice(1, 9, 3), slice(None, None, -1))
for s in [slice(1, 9, 3), slice(None, None, -1), slice(-3, None), slice(10, 0, -4), slice(7), slice(-100, 100, 5)]: print([s.indices(n) for n in (0, 1, 5, 12)])
print(fails(lambda: slice(1, 2, 0).indices(3)), fails(lambda: slice(1).indices(-1)))
b = b" a  b\tc "
print([b.rsplit(maxsplit=n) for n in range(5)], b"".rsplit(maxsplit=1), b"a,b,c".rsplit(b",", 1), b"  ".rsplit(None, 0))
print(fails(lambda: b"abc".partition(b"")), fails(lambda: b"abc".rpartition(b"")), fails(lambda: b"abc".translate(b"xyz")))
print(pow(2, -1, 7), pow(3, -4, 11), pow(-3, -1, 7), pow(3, -1, -7), pow(5, -1, 1), fails(lambda: pow(2, -1, 4)), pow(10, -3, 10**9 + 7))
t = datetime.datetime(2024, 2, 29, 13, 5, tzinfo=datetime.timezone.utc)
print(t.replace(tzinfo=None), t.replace(hour=1), t.replace(tzinfo=datetime.timezone(datetime.timedelta(hours=2))), datetime.time(1, 2, tzinfo=datetime.timezone.utc).replace(tzinfo=None, minute=5))
print(repr(datetime.timezone(datetime.timedelta(hours=1), "CET")), datetime.timezone(datetime.timedelta(hours=1), "CET").tzname(None), repr(datetime.timezone(datetime.timedelta(0))))
f = fractions.Fraction(7, 2)
print(f // 2.5, 7.5 // f, f // 2, 9 // f, -f // 0.5)
D = decimal.Decimal
print(D(-200).remainder_near(10), D(-203).remainder_near(10), D(203).remainder_near(D("1.25")), fails(lambda: D(3).scaleb(D("1.25"))), D(3).scaleb(2), D("NaN").logb(), D("-Infinity").logb(), D(250).logb())
a = array.array("i", [1])
try: a.fromfile(io.BytesIO(b"\x02\0\0\0"), 2)
except EOFError as e: print("EOFError", e, a)
try: a.fromfile(io.BytesIO(b"\x01\0\0\0\x02\0\0"), 2)
except ValueError as e: print("ValueError", e, a)
print(statistics.NormalDist(1.0, 2.0), uuid.UUID("12345678-1234-5678-1234-567812345678").time, fails(lambda: struct.Struct("<ih").iter_unpack(b"hello World")))
# functions of a type that do not get the object
print("abc".maketrans("ab", "xy"), str.maketrans("ab", "xy"), "cab".translate("q".maketrans("ab", "xy", "c")), "".maketrans({"a": "b"}))
print(str.maketrans("ab", "xy", "c"), "abcd".translate(str.maketrans("ab", "xy", "c")), str.maketrans({"a": "b", "c": None}), "abcd".translate({97: 98, 98: None}), "abcd".translate({97: "zz"}), str.maketrans("", ""))
print(fails(lambda: str.maketrans("ab", "x")), "abc".translate(str.maketrans("abc", "bca")), "aa".translate(str.maketrans("aa", "xy")))
print({1: 2}.fromkeys([3, 4], 5), dict.fromkeys([3, 4], 5), (7).from_bytes(b"\x01\x02", "big"), int.from_bytes(b"\x01\x02", "big"), (1.5).fromhex("0x1.8p1"), float.fromhex("0x1.8p1"))
print(b"zz".fromhex("0aff"), bytes.fromhex("0aff"))
# float.fromhex gave bytes
print([float.fromhex(x) for x in ["10", "0x1.8p1", " -0X.8P-3 ", "+1.", "0x1.fffffffffffffp1023", "0x1p-1074", "0x.8p-1074", "0x1.8p-1074", "0x1.00000000000008p0", "0x1.00000000000018p0", "0x1.000000000000080000001p0", "0x3p-1075", "-0", "0x0p99999999999", "inf", "-Infinity", "0x1p-99999999999"]])
print([fails(lambda: float.fromhex(x)) for x in ["", "0x", ".", "1p", "1p+", "1.2.3", "g", "0x1p1024", "0x1.fffffffffffff8p1023", "1p99999999999", "- 1", "0x1_0"]], float.fromhex("nan") != 0)
