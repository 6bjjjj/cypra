# enum of references, exceptions
from rng import xs_next, xs_mod

N = 250000                               # BENCH_N

class EndError(Exception): pass          # the text ends too early
class ParenError(Exception): pass        # a parenthesis is not closed
class TokenError(Exception): pass        # a character that does not belong here

enum Expr:
    Num(v: int)
    Neg(of: Expr)
    Paren(of: Expr)
    Bin(op: u8, l: Expr, r: Expr)

    # In u64, so that an overflow wraps around in the same way in every language. Division by zero raises ZeroDivisionError.
    def eval(self) -> u64:
        match self:
            case Num(v): return u64(v)
            case Neg(of): return u64(0) -% of.eval()
            case Paren(of): return of.eval()
            case Bin(op, l, r):
                a, b = l.eval(), r.eval()
                if op == ord("+"): return a +% b
                if op == ord("-"): return a -% b
                if op == ord("*"): return a *% b
                return a // b

# --- one random expression, and one in four of them is damaged ---

def emit_num(text: list[u8], v: int):
    if v >= 10: text.append(u8(ord("0") + v // 10))
    text.append(u8(ord("0") + v % 10))

def gen(text: list[u8], depth: int, seed: u64) -> u64:
    r = xs_next(seed)
    k = xs_mod(r, 8)
    if depth == 0 or k == 0:
        emit_num(text, 1 + xs_mod(r >> 8, 99))
        return r
    if k == 1:
        text += b"-"
        return gen(text, depth - 1, r)
    if k == 2:
        text += b"("
        r = gen(text, depth - 1, r)
        text += b")"
        return r
    r = gen(text, depth - 1, r)
    text += b" "
    text.append(b"+-*/"[xs_mod(r >> 16, 4)])
    text += b" "
    return gen(text, depth - 1, xs_next(r))

def corrupt(text: list[u8], seed: u64):
    kind = xs_mod(seed, 16)
    if kind == 0:
        for i in reversed(range(len(text))):
            if text[i] == ord(")"):
                text[i] = u8(ord(" "))
                return
        text[0] = u8(ord("#"))
    elif kind == 1: text[xs_mod(seed >> 8, len(text))] = u8(ord("#"))
    elif kind == 2: del text[len(text) // 2:]
    elif kind == 3: text += b" / 0"

# --- recursive descent ---

class Parser:
    text: list[u8]
    pos: int = 0
    nodes: int = 0

    # The next character that is no blank; 0 at the end
    def peek(self) -> u8:
        while self.pos < len(self.text):
            c = self.text[self.pos]
            if c != ord(" "): return c
            self.pos += 1
        return 0

    def node(self, e: Expr) -> Expr:
        self.nodes += 1
        return e

    def expr(self) -> Expr:
        left = self.term()
        while (op := self.peek()) in b"+-":
            self.pos += 1
            left = self.node(Expr.Bin(op, left, self.term()))
        return left

    def term(self) -> Expr:
        left = self.factor()
        while (op := self.peek()) in b"*/":
            self.pos += 1
            left = self.node(Expr.Bin(op, left, self.factor()))
        return left

    def factor(self) -> Expr:
        c = self.peek()
        if c == 0: raise EndError()
        if ord("0") <= c <= ord("9"):
            v = 0
            while self.pos < len(self.text) and ord("0") <= self.text[self.pos] <= ord("9"):
                v = v * 10 + self.text[self.pos] - ord("0")
                self.pos += 1
            return self.node(Expr.Num(v))
        self.pos += 1
        if c == ord("-"): return self.node(Expr.Neg(self.factor()))
        if c != ord("("): raise TokenError()
        e = self.expr()
        if self.peek() != ord(")"): raise ParenError()
        self.pos += 1
        return self.node(Expr.Paren(e))

    # The value of the whole text
    def run(self) -> u64:
        e = self.expr()
        if self.peek() != 0: raise TokenError()
        return e.eval()

def main():
    seed: u64 = 12345
    text: list[u8] = []
    chars = nodes = ok = end = paren = token = zero = 0
    total: u64 = 0
    for _ in range(N):
        seed = xs_next(seed)
        text.clear()
        corrupt(text, gen(text, 3 + xs_mod(seed, 4), seed >> 8))
        chars += len(text)
        parser = Parser(text)
        try:
            total = total *% 31 +% parser.run()
            ok += 1
        except EndError: end += 1
        except ParenError: paren += 1
        except TokenError: token += 1
        except ZeroDivisionError: zero += 1
        nodes += parser.nodes
    for x in (chars, nodes, ok, end, paren, token, zero): print(x)
    print(total)
