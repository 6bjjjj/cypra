# enum nodes on the heap, a str for every symbol
#
# Generates the text of N s-expressions, parses it into trees and walks them four times. The children of a list are linked from the last
# one to the first, as in the other languages: `last` is the last child of a list, `prev` the sibling before a node.
from rng import xs_next, xs_mod

N = 200000                               # BENCH_N
DEPTH = 4
PASSES = 4

enum Sexp:
    Sym(name: str, prev: Sexp?)
    Num(value: int, prev: Sexp?)
    List(last: Sexp?, prev: Sexp?)

# ---------------------------------------------------------------- generation

def add_symbol(text: list[u8], r: u64):
    for _ in range(3 + xs_mod(r, 12)):
        r = xs_next(r)
        text.append(u8(ord("a") + xs_mod(r, 26)))

def generate(text: list[u8], depth: int, seed: u64) -> u64:
    r = xs_next(seed)
    if depth == 0 or xs_mod(r, 4) == 0:
        if xs_mod(r >> 8, 2) == 0: add_symbol(text, r)
        else: text += str(xs_mod(r >> 16, 100000)).encode()
        text.append(u8(ord(" ")))
        return r
    text.append(u8(ord("(")))
    for _ in range(2 + xs_mod(r >> 24, 4)): r = generate(text, depth - 1, r)
    text.append(u8(ord(")")))
    text.append(u8(ord(" ")))
    return r

# ---------------------------------------------------------------- parsing

class Parser:
    text: str
    pos: int = 0
    count: int = 0

    # The next character that is no space; "" at the end of the text
    def peek(self) -> str:
        while self.pos < len(self.text) and self.text[self.pos] == " ": self.pos += 1
        return self.text[self.pos] if self.pos < len(self.text) else ""

    def node(self, prev: Sexp?) -> Sexp:
        c = self.peek()
        if c == "": raise ValueError("eof")
        self.count += 1
        if c == "(":
            self.pos += 1
            last: Sexp? = None
            while (c := self.peek()) != ")":
                if c == "": raise ValueError("unclosed")
                last = self.node(last)
            self.pos += 1
            return Sexp.List(last, prev)
        start = self.pos
        if c.isdigit():
            while self.pos < len(self.text) and self.text[self.pos].isdigit(): self.pos += 1
            return Sexp.Num(int(self.text[start:self.pos]), prev)
        while self.pos < len(self.text) and self.text[self.pos] not in (" ", "(", ")"): self.pos += 1
        return Sexp.Sym(self.text[start:self.pos], prev)

# ---------------------------------------------------------------- walking

# The pass p takes part in the result, so that the four walks are different computations.
def walk(node: Sexp, p: int) -> int:
    match node:
        case Sym(name, _): return len(name) + ord(name[0]) + p
        case Num(value, _): return value ^ p
        case List(last, _): return 1 + walk_chain(last, p)

def walk_chain(node: Sexp?, p: int) -> int:
    total = 0
    while node is not None:
        total += walk(node, p)
        match node:
            case Sym(_, prev) | Num(_, prev) | List(_, prev): node = prev
    return total

def main():
    text: list[u8] = []
    seed: u64 = 12345
    for _ in range(N): seed = generate(text, DEPTH, seed)

    parser = Parser(text.decode())
    roots: list[Sexp] = []
    error = ""
    try:
        while parser.peek() != "": roots.append(parser.node(None))
    except ValueError as e: error = e.message

    total = 0
    for p in range(PASSES):
        for root in roots: total += walk(root, p)
    print(len(text), parser.count, len(roots), len(error), total, sep="\n")
