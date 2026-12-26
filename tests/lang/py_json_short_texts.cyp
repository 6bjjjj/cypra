# json.dumps of texts around the lengths where the way of writing them changes: every byte at every place, names of dicts, both settings of ensure_ascii
import json

def mixed(h: int, s: str) -> int:
    for c in s.encode(): h = (h * 31 + int(c)) % 1000000007
    return h

letters = "abcdefghijklmnopqrstuvwxyz"
h = 7
for n in range(0, 21):
    s = letters[:n]
    print(json.dumps(s), json.dumps({s: s}), json.dumps([s, s], ensure_ascii=False))
    for at in range(n):
        for c in range(0, 128):
            t = s[:at] + chr(c) + s[at + 1:]
            h = mixed(h, json.dumps(t))
            h = mixed(h, json.dumps({t: n}, ensure_ascii=False))
        for o in ["\x80", "\xe9", "\u0628", "\u20ac", "\ud7ff", "\ue000", "\U0001f600"]:
            t = s[:at] + o + s[at + 1:]
            a, b = json.dumps(t), json.dumps(t, ensure_ascii=False)
            h = mixed(mixed(h, a), b)
            if n in (1, 2, 7, 13): print(a, len(b))
    print(n, h)
for t in ["\"", "\\", "a\"", "\"a", "\n", "\t\r", "abcde\n", "abcdef\"", "\"abcdef", "abcdefg\\", "\\abcdefg", "abcdefgh\x7f", "\x7fabcdefg", "abcdefghijklmn\x1f", "\x00", "a\x00b", "abcdefgh\x00", "      ", "        "]:
    print(json.dumps(t), json.dumps(t, ensure_ascii=False) == json.dumps(t), json.loads(json.dumps(t)) == t)
d = {"b": [1, True, None, 2.5, "x"], "a": {"long name of a member": [], "y": {}, "": [[], [[]], {"k": [0]}]}, "c": "\u0001"}
print(json.dumps(d))
print(json.dumps(d, sort_keys=True))
print(json.dumps(d, sort_keys=True, indent=2))
print(json.dumps(d, indent=1))
print(json.dumps(d, separators=(",", ":")))
out = ""
for k in range(300): out += json.dumps({"key" + str(k): [k, k * 0.5, str(k)]}, separators=(",", ":"))
print(len(out), mixed(1, out))
