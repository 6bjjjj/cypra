# Texts put together from three to six finished ones: every length around the limits of 15 bytes (in registers), 64 bytes and the ends of words,
# with letters of one, two, three and four bytes. The same text made in another way, its length, hash and characters must agree.
LETTERS = ["abcdefghijklmnopqrstuvwxyz0123456789", "aéüß", "سلام عليكم", "漢字かな", "a😀b", " "]

def text(n: int, kind: int, start: int) -> str:
    row = LETTERS[kind]
    s = ""
    for i in range(n): s += row[(start + i) % len(row)]
    return s

wrong = 0
total = 0
def same(x: str, parts: list[str]):
    global wrong, total
    y = "".join(parts)
    total = (total * 31 + len(x) + sum(ord(c) for c in x)) % 1000000007
    d = {y: 1}
    if x != y or len(x) != sum(len(p) for p in parts) or x not in d or x.encode() != y.encode() or x[::-1] != y[::-1] or x.upper() != y.upper():
        wrong += 1
        if wrong < 5: print("wrong:", repr(x), repr(y))

def forms(a: str, b: str, c: str):
    same('"' + a + '"', ['"', a, '"'])
    same(f"{a}={b}", [a, "=", b])
    same(f"<{a}>{b}</{a}>", ["<", a, ">", b, "</", a, ">"])
    same(f"{a}{b}{c}", [a, b, c])
    same("(" + a + ", " + b + ")", ["(", a, ", ", b, ")"])
    same(f"{a}, {b}, {c}", [a, ", ", b, ", ", c])
    same("a long literal in front, " + a + b, ["a long literal in front, ", a, b])
    same(f"{a}" + "é" + f"{b!s}" + c, [a, "é", b, c])
    same("" + a + "" + b + "", [a, b])

for n in range(0, 40):
    for m in (0, 1, 2, 5, 7, 8, 9, 13, 14, 15, 16, 17, 31, 33, 64, 70):
        forms(text(n, 0, n), text(m, 0, m), "x")
for ka in range(len(LETTERS)):
    for kb in range(len(LETTERS)):
        for n in range(0, 20, 3):
            for m in (0, 1, 4, 6, 11, 30): forms(text(n, ka, n), text(m, kb, 1), text(n % 4, 0, 2))

# pieces are evaluated from left to right, and an exception in one of them leaves nothing behind
order: list[str] = []
def say(s: str) -> str:
    order.append(s)
    if s == "stop": raise ValueError(s)
    return s
print(f"{say('one')}-{say('two')}-{say('three')}", "[" + say("four") + "]", order)
try: print("(" + say("five") + say("stop") + say("six") + ")")
except ValueError as e: print("stopped at", e, order[-2:])

# in a loop where the text grows and in one that keeps them all
keep: list[str] = []
word = "k"
for i in range(3000):
    word = "<" + word[-20:] + ">"
    keep.append(f"{word}:{word[:3]}:{word[-2:]}")
print(len(keep), len("".join(keep)), keep[2], keep[-1])
print("wrong:", wrong, "checksum:", total)
