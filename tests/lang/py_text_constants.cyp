# Constants as arguments of methods of texts that come from expressions with a body of their own: each is evaluated once
def twice(f, s: str) -> str: return f(s) + f(s)
def pick(xs: list[str], i: int) -> str: return xs[i]
def words(n: int):
    for i in range(n): yield " w" + str(i) + "\t"
count = [0]
def note(s: str) -> str:
    count[0] += 1
    return s
def main():
    base = " \t<text>\t "
    print(twice(lambda s: s + base, "a ").strip(" \t"), "|", twice(lambda s: s[1:], " \tb").strip(" \tb"))
    print(pick([" x ", "\ty\t"], 1).strip(" \t"), pick(["\u0645", "b"], 0) in "\u0645\u0631", [c for c in "ab\u0645"][2] in "\u0645\u0631\u062d")
    print([w.strip(" \t") for w in words(3)], "".join([w for w in words(2)]).strip("\t "), {i: " v " for i in range(3)}[1].strip(" v"))
    print(note(" once ").strip(" \t"), count[0], note("\u0645") in "\u0645", count[0], note("a").strip("ab") == "", count[0])
    print(note("x") in "", note("") in "", note("") in "abc", note("bc") in "abc", note("ac") in "abc", count[0])
    k = 3
    def inner(s: str) -> str: return s * k
    print((lambda q: inner(q))("- ").strip("- ") == "", (lambda: "\u0631")() in "\u0645\u0631")
main()
