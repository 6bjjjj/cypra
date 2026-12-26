def text(R): return "".join(R.choice(["a", "b", "xyz", " ", "\\n", "\\\"", "\\\\", "\\/", "\\t", "\\u0041", "\\u20ac", "\\ud83d\\ude00", "é", "€", "😀", "0", "longer text without anything", "\\b\\f\\r", "\\u001f", "\x7f", "\\u00e9"]) for _ in range(R.randint(0, 5)))
def number(R): return R.choice(["0", "-0", "7", "-12", "123456789", "9223372036854775807", "-9223372036854775808", "1.5", "-0.25", "1e5", "1E-3", "2.5e+10", "123456789012345678.5", "0.000001", "1e400", "-1e-400", "3.0", "1e16", "1e22", "0.1", "5e-324", repr(R.uniform(-1e3, 1e3)), repr(R.uniform(-1, 1) * 10.0 ** R.randint(-300, 300))])
def value(R, d):
    if d <= 0 or R.random() < .35: return R.choice(["true", "false", "null", number(R), number(R), number(R), '"' + text(R) + '"', '"' + text(R) + '"'])
    b = R.choice(["", "", "", " ", "\n  ", "\t", "\r\n"])
    if R.random() < .5: return "[" + b + ("," + b).join(value(R, d - 1) for _ in range(R.randint(0, 4))) + b + "]"
    return "{" + b + ("," + b).join(f'"{text(R)}{R.randint(0, 3)}"{b}:{b}{value(R, d - 1)}' for _ in range(R.randint(0, 4))) + b + "}"
def broken(R, s):
    i = R.randint(0, len(s)); r = R.randint(0, 8)
    if r == 0: return s[:i]
    if r == 1: return s[i:]
    if r == 2: return s[:i] + R.choice(['"', "\\", "{", "}", "[", "]", ",", ":", "x", "0", "-", ".", "e", " ", "\n", "\x00", "\x1f", "é", "\\u12", "\\ud800", "\\x", "NaN", "Infinity", "-Infinity", "nul", "tru", "+1", "01", "1.", ".5", "\ufeff", "\u00a0", "٣"]) + s[i:]
    if r == 3: return s[:i] + s[i + 1:]
    if r == 4: return s[:i] + s[i + 1 + R.randint(0, 5):]
    if r == 5: return s + R.choice([" ", "x", "]", "}", ",", "\n", "1"])
    if r == 6: return s[:i] + s[R.randint(0, len(s)):]
    return s
def cases(R, n):
    for _ in range(n):
        s = value(R, R.randint(0, 3)); s = broken(R, s) if R.random() < .6 else s
        yield "\t".join([s.encode("utf-8", "surrogatepass").hex(), R.choice(["", "", "0", "1", "2", "4", "-1", "t", "--"]), str(R.randint(0, 1)), str(R.randint(0, 1)), str(R.randint(0, 1)), R.choice(["", "", ",:", ", |: ", ";|=", ",|: "])])
def known(case, x, y):
    import json
    s = bytes.fromhex(case.split("\t")[0]).decode("utf-8", "replace")
    def big(v): return isinstance(v, int) and not isinstance(v, bool) and not -2**63 <= v < 2**63 or isinstance(v, list) and any(map(big, v)) or isinstance(v, dict) and any(map(big, v.values()))
    try: v = json.loads(s)
    except Exception: return
    if big(v): return "whole numbers beyond 64 bits become floats"
    if "\\ud" in s.lower(): return "half a pair of surrogates becomes U+FFFD: a text holds characters only"
