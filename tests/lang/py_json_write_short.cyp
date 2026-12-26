# json.dumps of short texts (looked at eight characters at a time), of numbers with few places, and a list of bytes that grows by short texts
import json
import hashlib

def digest(parts: list[str]) -> str: return hashlib.md5("\n".join(parts).encode()).hexdigest()

def texts():
    letters = "abcdefghijklmnopqrstuvwxyz"
    odd = ['"', "\\", "\n", "\t", "\r", "\b", "\f", "\x00", "\x1f", " ", "!", "#", "[", "]", "~", "\x7f", "\x80", "\xa0", "\xa2", "\xdc", "\u0622", "\u20ac", "\uffff", "\U0001f600"]
    for ascii in [True, False]:
        for n in range(0, 20):
            plain = letters[:n]
            out = [json.dumps(plain, ensure_ascii=ascii)]
            for c in odd:
                for at in range(0, n + 1): out.append(json.dumps(plain[:at] + c + plain[at:], ensure_ascii=ascii))
                out.append(json.dumps(c * n, ensure_ascii=ascii))
            print(ascii, n, len(out), digest(out))
    print(json.dumps('say "hi"'), json.dumps("a\\b"), json.dumps("12345678\x7f"), json.dumps("12345678\x7f", ensure_ascii=False))

def layouts():
    d = {"": "", "k": "v", "name": "0.1234567 1234", "eight888": "exactly 16 chars", "a longer name than sixteen": "and a longer text than sixteen"}
    print(json.dumps(d))
    print(json.dumps(d, separators=(",", ":")))
    print(json.dumps(d, separators=("", "")))
    print(json.dumps(d, separators=(" , a long one that is no short text ", " => ")))
    print(json.dumps([[1, 2], [3]], indent=0))
    print(json.dumps([[1, 2], [3], []], indent=2))
    print(json.dumps({"a": [1.5, 2.0], "b": [], "c": [0.25]}, indent=3, sort_keys=True))
    print(len(json.dumps([d] * 300)), hashlib.md5(json.dumps([d] * 300).encode()).hexdigest())

def numbers():
    for x in [0.0, -0.0, 0.1, 0.5, 1.0, -1.0, 0.0001, 0.00010001, 0.00009999, 0.001, 0.12345678, 0.123456789, 0.99999999, 0.999999999, 1.00000001, 9999999.5, 9999999.99999999,
              10000000.5, 10000000.25, 99999999.125, 123456.78901234, 0.30000000000000004, 0.00000001, 1e-05, 0.00012, 0.0009765625, 65.613617, -65.613616999999977, 1e7, 1e22, 1.7976931348623157e308,
              5e-324, 0.1 + 0.7, 2.675, 4503599627370497.5, 0.10000001, 3.10000000, 100.00000001, 0.00010000000000000002]:
        print(x, repr(x), json.dumps(x), f"{x}", str(-x))
    # numbers with 0 to 10 places on both sides of the places that are written at once, then their neighbours
    seed, out = 12345, []
    for k in range(60000):
        seed = (seed * 1103515245 + 12345) % 2147483648
        places = k % 11
        x = (seed % 10 ** min(places + k // 11 % 8, 9)) / 10 ** places
        out.append(repr(x))
        out.append(repr(x * 1.0000000000000002))
        out.append(repr(x * 0.9999999999999999))
    print(len(out), digest(out))

def pieces():
    out = bytearray()
    for k in range(3000):
        out += ("x" * (k % 18)).encode()
        out += str(k).encode()
        word = "\u0627\u0644"[:k % 3]
        out += word.encode()
    print(len(out), hashlib.md5(bytes(out)).hexdigest())
    few = bytearray()
    for word in ["", "a", "0123456", "01234567", "0123456789abcde", "0123456789abcdef", "z"]:
        few += word.encode()
        print(len(few), bytes(few))

texts()
layouts()
numbers()
pieces()
