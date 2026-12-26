# EXPECTED: see each line
# ACTUAL:   True False / 1200 (was 1200.0, fixed in the 12:43 compiler) / inf / 144
a = 9007199254740993
b = 9007199254740992.0
print(a == b, a > b, "expected False True")
print(round(1234, -2), "expected 1200")
try:
    print(0.0 ** -1, "expected ZeroDivisionError")
except ZeroDivisionError as e: print("ok")
print(u8(200) << 1, "expected OverflowError or 400; int raises for 1 << 63")
