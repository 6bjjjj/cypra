# Small functions that only put a text together, as pieces of other texts: the same text, every argument evaluated once and in order
def quote(s: str) -> str: return '"' + s.replace("\\", "\\\\").replace('"', '\\"') + '"'
def pair(k: str, v: int) -> str: return f"{k}={v}"
def twice(s: str) -> str: return s + s + "."
def swapped(a: str, b: str) -> str: return f"{b}{a}{b!r}"
def constant() -> str: return "a" + str(7) + "b"
def loud(s: str) -> str: return f"<{s.upper()}|{s.strip()}|{s.lower()}>"

def marked(s: str, xs: list[int]) -> str: return s + "!" + s

class Point:
    name: str
    x: int
    def __init__(self, name: str, x: int):
        self.name = name
        self.x = x
    def shown(self) -> str: return f"{self.name}@{self.x}"

log: list[str] = []
def note(s: str) -> str:
    log.append(s)
    return s

def number(n: int) -> int:
    log.append(str(n))
    return n

def main():
    words = ["", "a", 'say "hi"', "back\\slash", "a word of more than fifteen bytes", "\u00e4\u00f6\u20ac\U0001F600"]
    for w in words:
        print(f"[{quote(w)}]")
        print("x" + quote(w) + "y" + twice(w))
        print(f"{swapped(w, quote(w))}/{loud(' ' + w)}")
    print(",".join([quote(w) for w in words]))
    print(", ".join(f"{quote(w)}:{len(w)}" for w in words))
    print("-".join([pair(w, k) for k, w in enumerate(words)]))
    print(f"{constant()}{constant()}")
    # order and number of the evaluations
    print(f"{swapped(note('1'), note('2'))}{pair(note('3'), number(4))}" + quote(note("5")))
    print(log)
    # the argument changes while the text is put together
    s = "s"
    t = f"{twice(s)}{s}"
    for _ in range(3):
        s += quote(s)
        t = quote(t) + s
    print(s, t)
    p = Point("p", -3)
    line = f"{p.shown()};"
    p.x = 10
    print(line + p.shown())
    # a new list as an argument, also where the text is only made after an error; objects that exist only for the call
    for k in range(3):
        assert "a" + marked("s", [i + 1 for i in [5, 6]]) != "a", f"{marked('t', [i + 1 for i in [5, 6]])}"
        try: assert k < 1, f"{marked('u', [i + k for i in [5, 6]])}{Point('q', k).shown()}"
        except AssertionError as e: print(f"{quote(str(e))}")
    # numbers around one digit
    ns = [0, 1, 9, 10, -1, -9, -10, 99, 100, 9223372036854775807, -9223372036854775807 - 1]
    print("".join([f"{n}," for n in ns]))
    text = ""
    for n in ns: text += f"{n}|{pair('n', n)} "
    print(text)
    # over the end of the buffer at every length
    for k in range(180, 220):
        a = "x" * k
        r = f"{a}{k % 10}{quote(a[:k % 7])}{k % 10}"
        if len(r) != k + 4 + k % 7 or r[k] != str(k % 10) or r[-1] != str(k % 10): print("wrong", k, r)
    try:
        print(f"{quote('before')}{quote(words[17])}")
    except IndexError: print("IndexError")

main()
