# float() of at most 15 characters has a quick path for digits with one point and a minus: it gives the same as the careful reader, to which 16 spaces
# behind the number lead, and as CPython, for every length and every place of the point; everything else goes to the careful reader
import struct

def bits(x: float) -> int: return struct.unpack("<q", struct.pack("<d", x))[0]

def show(s: str):
    try: print(ascii(s), repr(float(s)))
    except ValueError as e: print(ascii(s), "ValueError", ascii(str(e)))

for s in ["0", "-0", "0.0", "-0.0", ".5", "-.5", "5.", "-5.", ".", "-.", "-", "", "--1", "1-", "1.2.3", "..", "1..", "+1.5", "+.5", "-+1", " 1.5", "1.5 ", "\t2\n", "1_000.5", "1_", "_1", "1._5",
        "1e5", "1.5e-3", "1E+2", "e5", "1e", "inf", "-inf", "nan", "infinity", "Infinity", "1,5", "1/2", "1:2", "0x10", "12a", "a12", "1 2", "-1-1", "007", "-007.50", "\0", "1\0", "1.\0", "\x001",
        "000000000000000", "999999999999999", "-99999999999999", ".99999999999999", "99999999999999.", "9999999.9999999", "-.0000000000001", "0.0000000000001", "12345678", "1234567.8", "12345678.9",
        "123456789", "-12345678", "-1234567.8", "0.1", "0.2", "0.3", "2.675", "1.005", "\u0663.\u0665", "\u0663", "\u00e9", "1\u00e9", "1.\u00e9", "\u20031.5"]: show(s)

state = 7
def rand(n: int) -> int:
    global state
    state = (state * 1103515245 + 12345) % 2147483648
    return state // 65536 % n

total, wrong = 0, 0
for n in range(1, 16):
    for at in range(-1, n):
        for minus in (False, True):
            if minus and n == 15 or n == 1 and at >= 0: continue
            for turn in range(40):
                digits = [str(rand(10)) if turn % 4 else "09"[rand(2)] for _ in range(n)]
                if at >= 0: digits[at] = "."
                s = ("-" if minus else "") + "".join(digits)
                a, b = float(s), float(s + " " * 16)
                if bits(a) != bits(b):
                    wrong += 1
                    print("different:", s, a, b)
                total = (total * 31 + bits(a)) % 1000000007
print(total, wrong)

# one wrong character at every place
bad = 0
for n in range(1, 16):
    for at in range(n):
        for c in "/:-+ axeE,\0\t\n\r\x1f\x7f\u0085\u00a0\u00ae\u00b0\u0665":
            s = "1" * at + c + "2" * (n - at - 1)
            try: v = repr(float(s))
            except ValueError: v = "no"
            try: w = repr(float(s + " " * 16))
            except ValueError: w = "no"
            if v != w: print("different:", repr(s), v, w)
            bad += v == "no"
print(bad)
