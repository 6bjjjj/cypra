# containers that are written where they are used: `c in b"+-"`, `x in [1, 2, 3]`, `"abc"[i]`, and names that stand for one text or table
VOWELS = "aeiou"
QUOTE, SEP = '"', ","
SIGNS = b"+-*/"
PRIMES = [2, 3, 5, 7, 11, 13]
EMPTY = ""

calls: list[str] = []
def noted(name: str, x: int) -> int:
    calls.append(name)
    return x
def noted_text(name: str, x: str) -> str:
    calls.append(name)
    return x

def numbers():
    print([x for x in range(-5, 12) if x in [1, 2, 3]])
    print([x for x in range(-5, 12) if x in {-3, 0, 5, 9}])
    print([x for x in range(-5, 12) if x not in (4, 6, 8)])
    print([x for x in range(-70, 300) if x in [-64, -1, 0, 63, 64, 65, 127, 128, 200, 255, 256]])
    print([x for x in range(0, 5000, 7) if x in [0, 7, 14, 700, 701, 4095, 4900]])
    print([x for x in range(100) if x in {1, 4, 9, 16, 25, 36, 49, 64, 81, 100, 121, 144, 169, 196, 225, 256, 289, 10 ** 6, 10 ** 12}])
    big = 9223372036854775807
    for x in [big, big - 1, -big, -big - 1, 0]:
        print(x in [big, 1, 5, -big - 1], x in [big - 2, big - 1, big], x in [-big - 1, -big, -big + 1], x in {0, big})
    print(3 in [3, 3, 3], 3 in [], 4 in [3, 3], 0 in [0])
    print([f in [0.5, 1.0, -2.5] for f in (0.5, 0.25, 1.0, -2.5)], 0.0 in [-0.0], float("nan") in [1.0, 2.0])
    print(True in [False], False in [False], (1, 2) in [(0, 1), (1, 2)], (2, 1) in [(0, 1), (1, 2)])
    a, b = 3, 8
    print([x in [a, b] for x in range(2, 9)], [x in {a, a + 1, b * 2} for x in range(2, 18)])

def bytes_and_tables():
    n = [0, 0, 0, 0]
    for c in b"a + b*(c - 12) / d\n\tx_1;":
        if c in b"+-*/": n[0] += 1
        elif c in b" \t\n": n[1] += 1
        elif c in b"0123456789": n[2] += 1
        elif c in b"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ_": n[3] += 1
    print(n, sum(int(c in SIGNS) for c in b"1+2-3*4"))
    print([int(c) for c in b"\x00\x01\x3e\x3f\x40\x41\x7e\x7f\x80\x81\xbe\xbf\xc0\xc1\xfe\xff" if c in b"\x00\x3f\x40\x7f\x80\xbf\xc0\xff"])
    print([int(b"+-*/"[i]) for i in range(4)], b"+-*/"[-1], b"abc"[-3], [int(SIGNS[i]) for i in range(-4, 4)])
    print([[10, 20, 30][i % 3] for i in range(7)], ["zero", "one", "two"][2], [1.5, 2.5][-1], [["a", "b", "c"][i] for i in range(-3, 3)])
    print([x for x in range(20) if x in PRIMES], len(PRIMES), PRIMES[2])
    s = 0
    for c in b"\x01\x02\xff": s = s * 256 + c
    print(s)
    for i in (3, -4, 100):
        try: print([1, 2, 3][i])
        except IndexError: print("no element", i)
        try: print(b"xyz"[i])
        except IndexError: print("no byte", i)

def texts():
    line = "The quick (brown) fox, 42 + 17 = \"59\"; \u00e4\u20ac z"
    print([i for i in range(len(line)) if line[i] in "()\",;"])
    print("".join(c for c in line if c in VOWELS), sum(1 for c in line if c in "0123456789"), sum(1 for c in line if c not in "abc xyz"))
    print([w in "one two three" for w in ("one", "t", "", "ree", "four", "e t", "\u20ac")], "" in VOWELS, "ei" in VOWELS, "ea" in VOWELS)
    print([w in ["if", "else", "while"] for w in ("if", "else", "els", "whiles", "")], [w in {"x", "yy", ""} for w in ("x", "y", "yy", "")])
    print([c in "\u00e4\u20ac" for c in line if ord(c) > 100], line[-1] in "xyz", line[3] in " ", line[-2] in " ")
    print([c == QUOTE for c in 'a"b'], [c == SEP for c in "a,b"], QUOTE + SEP + VOWELS + EMPTY, "x" in EMPTY, "" in EMPTY)
    keep = VOWELS
    print(keep is VOWELS, keep == "aeiou", len(VOWELS), VOWELS[1:3], VOWELS.upper())
    for i in (5, 100, -100):
        try: print("abc"[i] in "abc")
        except IndexError: print("no character", i)

# the order of texts and single characters
def compared():
    words = ["", "a", "b", "aa", "ab", "ba", "`", "A", "\u00e4", "\u20ac", "0", "9", "95", "~", "\x7f", "\x00"]
    for w in words: print(w < "a", w <= "a", w > "a", w >= "a", "a" < w, "a" <= w, "a" > w, "a" >= w, "0" <= w <= "9", w < "ab", w >= "\u00e4", w < "", sep=" ")
    s = "0az9 \u00e4A"
    print([s[i] < "a" for i in range(len(s))], [s[i] >= "a" for i in range(len(s))], ["a" <= s[-i - 1] <= "z" for i in range(len(s))], [QUOTE > s[i] for i in range(4)])
    try: print("abc"[7] < "x")
    except IndexError: print("no character")

# what a character is, alone and as a part of a text
def kinds():
    line = "".join(chr(i) for i in range(128)) + "\u00e4\u00c4\u0663\u00a0\u4e2d\u00b2"
    for name in ("digit", "alpha", "alnum", "space", "upper", "lower"):
        a = b = c = 0
        for k, x in enumerate(line):
            two = x + line[k - 1]
            if name == "digit": p, q, r = x.isdigit(), line[k].isdigit(), two.isdigit()
            elif name == "alpha": p, q, r = x.isalpha(), line[k].isalpha(), two.isalpha()
            elif name == "alnum": p, q, r = x.isalnum(), line[k].isalnum(), two.isalnum()
            elif name == "space": p, q, r = x.isspace(), line[k].isspace(), two.isspace()
            elif name == "upper": p, q, r = x.isupper(), line[k].isupper(), two.isupper()
            else: p, q, r = x.islower(), line[k].islower(), two.islower()
            a = (a * 3 + int(p) + k) % 1000003
            b = (b * 3 + int(q) + k) % 1000003
            c = (c * 3 + int(r) + k) % 1000003
        print(name, a, b, c, "".isdigit(), "".isspace())
    print(sum(ord(x) * k for k, x in enumerate(line)), sum(ord(line[k]) for k in range(len(line))))
    try: print(ord(line[:2]))
    except TypeError: print("two characters")
    except ValueError: print("two characters")
    try: print("ab"[5].isdigit())
    except IndexError: print("none")

class Parts:
    def __init__(self, a: int): self.a = a
    def fill(self, b: int): self.b = b

# every part is evaluated once and in order, also when nothing is found
def order():
    print(noted("x", 3) in [1, 2, 3], noted("y", 9) in [], noted("a", 1) in [noted("b", 2), noted("c", 1), noted("d", 3)])
    print(noted_text("t", "e") in "hello", noted_text("u", "lo") in {"lo", "x"}, [5, 6, 7][noted("i", 1)])
    print(calls)
    p = Parts(5)
    for x in (5, 6):
        try: print(x in [p.a, p.b], x in {p.a, 7})
        except AttributeError: print("no b", x in [p.a, 9])
    p.fill(6)
    print([x in [p.a, p.b] for x in (4, 5, 6)], [x in [10 // p.a, p.a + p.b, len(calls)] for x in (2, 9, 11)])
    try: print(5 in [5, 1 // (p.a - 5)])
    except ZeroDivisionError: print("divided")
    xs = [1, 2, 3]
    ys = [x for x in range(5) if x in xs]
    xs.append(0)
    print(ys, [x for x in range(5) if x in xs])
    tens = [10, 20]
    tens[0] = 11
    print(10 in tens, 11 in tens)
    n = 5
    print((n := n * n) in [4, 9, 25], n, [k * k in [4, 9, 25] for k in range(6)])

numbers()
bytes_and_tables()
texts()
compared()
kinds()
order()
