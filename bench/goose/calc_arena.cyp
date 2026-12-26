# arena cleared per input, u32 links, exceptions
from rng import xs_next, xs_mod

N = 250000                               # BENCH_N

BLANK: u8 = 32
HASH: u8 = 35
OPEN: u8 = 40
CLOSE: u8 = 41
STAR: u8 = 42
PLUS: u8 = 43
MINUS: u8 = 45
SLASH: u8 = 47
OPERATORS = b"+-*/"
BY_ZERO = b" / 0"

# The kind of a node is one of these or the character of its operator.
NUM: u8 = 0
NEG: u8 = 1
PAREN: u8 = 2

struct Node:
    kind: u8
    a: u32                               # the number, or the place of the (first) operand
    b: u32

class EndError(Exception): pass          # the text ends too early
class ParenError(Exception): pass        # a parenthesis is not closed
class TokenError(Exception): pass        # a character that does not belong here
# Made once: a bad text is no rare event here.
END = EndError()
NOT_CLOSED = ParenError()
TOKEN = TokenError()
ZERO = ZeroDivisionError()

# --- one random expression, and one in four of them is damaged ---

def gen(text: list[u8], depth: int, seed: u64) -> u64:
    r = xs_next(seed)
    k = r & 7
    if depth == 0 or k == 0:
        v = u32(int(r >> 8) % 99) +% 1
        if v >= 10: text.append(u8(v // 10 +% 48))
        text.append(u8(v % 10 +% 48))
        return r
    if k == 1:
        text.append(MINUS)
        return gen(text, depth -% 1, r)
    if k == 2:
        text.append(OPEN)
        r = gen(text, depth -% 1, r)
        text.append(CLOSE)
        return r
    r = gen(text, depth -% 1, r)
    text.append(BLANK)
    text.append(OPERATORS[int(r >> 16 & 3)])
    text.append(BLANK)
    return gen(text, depth -% 1, xs_next(r))

def corrupt(text: list[u8], seed: u64):
    kind = xs_mod(seed, 16)
    if kind == 0:
        for i in range(len(text) - 1, -1, -1):
            if text[i] == CLOSE:
                text[i] = BLANK
                return
        text[0] = HASH
    elif kind == 1: text[xs_mod(seed >> 8, len(text))] = HASH
    elif kind == 2: del text[len(text) // 2:]
    elif kind == 3: text.extend(BY_ZERO)

# --- recursive descent ---

@inline
def node(pool: list[Node], kind: u8, a: u32, b: u32) -> u32:
    pool.append(Node(kind, a, b))
    return u32(len(pool) - 1)

# The place of the next character that is no blank. Usually there is one blank or none: adding the result of the comparison leaves the
# processor nothing to guess.
@inline
def skip(text: list[u8], pos: int) -> int:
    pos += int(text[pos] == BLANK)
    while text[pos] == BLANK: pos += 1
    return pos

# These read an operand from text[pos] on, the text ends with a 0, and append its nodes to the pool, the node of the whole operand last.
# They return the place of that node and the one of the next character in the text that is no blank.
def expr(text: list[u8], pool: list[Node], pos: int) -> (u32, int):
    a, pos = term(text, pool, pos)
    while True:
        op = text[pos]
        if op != PLUS and op != MINUS: return a, pos
        b, pos = term(text, pool, pos + 1)
        a = node(pool, op, a, b)

def term(text: list[u8], pool: list[Node], pos: int) -> (u32, int):
    a, pos = factor(text, pool, pos)
    while True:
        op = text[pos]
        if op != STAR and op != SLASH: return a, pos
        b, pos = factor(text, pool, pos + 1)
        a = node(pool, op, a, b)

def factor(text: list[u8], pool: list[Node], pos: int) -> (u32, int):
    pos = skip(text, pos)
    c = text[pos]
    if 48 <= c <= 57:
        v = int(c) - 48
        pos += 1
        while 48 <= text[pos] <= 57:
            v = v * 10 + (text[pos] - 48)
            pos += 1
        return node(pool, NUM, u32(v), 0), skip(text, pos)
    if c == MINUS:
        a, pos = factor(text, pool, pos + 1)
        return node(pool, NEG, a, 0), pos
    if c == 0: raise END
    if c != OPEN: raise TOKEN
    a, pos = expr(text, pool, pos + 1)
    if text[pos] != CLOSE: raise NOT_CLOSED
    return node(pool, PAREN, a, 0), skip(text, pos + 1)

# In u64, so that an overflow wraps around in the same way in every language
def eval(pool: list[Node], i: u32) -> u64:
    n = pool[i]
    if n.kind == NUM: return u64(n.a)
    a = eval(pool, n.a)
    if n.kind <= PAREN:                  # (a ^ m) - m is a for m = 0 and -a for m = -1: no branch
        m = u64(0) -% u64(n.kind & NEG)
        return (a ^ m) -% m
    b = eval(pool, n.b)
    if n.kind == SLASH:
        if b == 0: raise ZERO
        return a // b
    if n.kind == STAR: return a *% b
    m = u64(0) -% u64(n.kind >> 2 & 1)   # '+' is 43, '-' is 45
    return a +% (b ^ m) -% m

def run(text: list[u8], pool: list[Node]) -> u64:
    root, pos = expr(text, pool, 0)
    if text[pos] != 0: raise TOKEN
    return eval(pool, root)

def main():
    seed: u64 = 12345
    text: list[u8] = []
    pool: list[Node] = []
    chars = nodes = ok = end = paren = token = zero = 0
    total: u64 = 0
    for _ in range(N):
        seed = xs_next(seed)
        text.clear()
        corrupt(text, gen(text, 3 + xs_mod(seed, 4), seed >> 8))
        chars += len(text)
        text.append(0)
        pool.clear()
        try:
            total = total *% 31 +% run(text, pool)
            ok += 1
        except EndError: end += 1
        except ParenError: paren += 1
        except TokenError: token += 1
        except ZeroDivisionError: zero += 1
        nodes += len(pool)
    for x in (chars, nodes, ok, end, paren, token, zero): print(x)
    print(total)
