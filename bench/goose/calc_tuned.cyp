# buffers of fixed size, u32 links, exceptions
from rng import xs_next, xs_mod

N = 250000                               # BENCH_N
ROOM = 512                               # a text has at most 5 * 2 ** 6 + 1 characters, and never more nodes than characters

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

nodes = 0                                # every node ever built, bad inputs included

class EndError(Exception): pass          # the text ends too early
class ParenError(Exception): pass        # a parenthesis is not closed
class TokenError(Exception): pass        # a character that does not belong here
# Made once: a bad text is no rare event here.
END = EndError()
NOT_CLOSED = ParenError()
TOKEN = TokenError()
ZERO = ZeroDivisionError()

# --- one random expression, and one in four of them is damaged ---

# Writes an expression from text[n] on. Returns the state of the random numbers and the end of the text.
def gen(text: list[u8], n: u32, depth: int, seed: u64) -> (u64, u32):
    r = xs_next(seed)
    k = r & 7
    if depth == 0 or k == 0:
        v = u32(int(r >> 8) % 99) +% 1
        text[n] = u8(v // 10 +% 48)
        n = n +% u32(v >= 10)            # a leading zero is overwritten
        text[n] = u8(v % 10 +% 48)
        return r, n +% 1
    if k == 1:
        text[n] = MINUS
        return gen(text, n +% 1, depth -% 1, r)
    if k == 2:
        text[n] = OPEN
        r, n = gen(text, n +% 1, depth -% 1, r)
        text[n] = CLOSE
        return r, n +% 1
    r, n = gen(text, n, depth -% 1, r)
    text[int(n) + 2] = BLANK             # the last place first: when it exists, the compiler knows that the others do
    text[int(n) + 1] = OPERATORS[int(r >> 16 & 3)]
    text[n] = BLANK
    return gen(text, n +% 3, depth -% 1, xs_next(r))

# Returns the new end of the text.
def corrupt(text: list[u8], n: int, seed: u64) -> int:
    kind = xs_mod(seed, 16)
    if kind == 0:
        for i in range(n - 1, -1, -1):
            if text[i] == CLOSE:
                text[i] = BLANK
                return n
        text[0] = HASH
    elif kind == 1: text[xs_mod(seed >> 8, n)] = HASH
    elif kind == 2: return n // 2
    elif kind == 3:
        for c in BY_ZERO:
            text[n] = c
            n += 1
    return n

# --- recursive descent ---

@inline
def node(pool: list[Node], i: u32, kind: u8, a: u32, b: u32) -> u32:
    global nodes
    nodes += 1
    pool[i] = Node(kind, a, b)
    return i

# The place of the next character that is no blank. Usually there is one blank or none: adding the result of the comparison leaves the
# processor nothing to guess.
@inline
def skip(text: list[u8], pos: int) -> int:
    pos += int(text[pos] == BLANK)
    while text[pos] == BLANK: pos += 1
    return pos

# These read an operand from text[pos] on, the text ends with a 0, and write its nodes into the pool from place i on, the node of the
# whole operand last. They return the place of that node and the one of the next character in the text that is no blank.
def expr(text: list[u8], pool: list[Node], pos: int, i: u32) -> (u32, int):
    a, pos = term(text, pool, pos, i)
    while True:
        op = text[pos]
        if op != PLUS and op != MINUS: return a, pos
        b, pos = term(text, pool, pos + 1, a +% 1)
        a = node(pool, b +% 1, op, a, b)

def term(text: list[u8], pool: list[Node], pos: int, i: u32) -> (u32, int):
    a, pos = factor(text, pool, pos, i)
    while True:
        op = text[pos]
        if op != STAR and op != SLASH: return a, pos
        b, pos = factor(text, pool, pos + 1, a +% 1)
        a = node(pool, b +% 1, op, a, b)

def factor(text: list[u8], pool: list[Node], pos: int, i: u32) -> (u32, int):
    pos = skip(text, pos)
    c = text[pos]
    if 48 <= c <= 57:
        v = int(c) - 48
        pos += 1
        while 48 <= text[pos] <= 57:
            v = v * 10 + (text[pos] - 48)
            pos += 1
        return node(pool, i, NUM, u32(v), 0), skip(text, pos)
    if c == MINUS:
        a, pos = factor(text, pool, pos + 1, i)
        return node(pool, a +% 1, NEG, a, 0), pos
    if c == 0: raise END
    if c != OPEN: raise TOKEN
    a, pos = expr(text, pool, pos + 1, i)
    if text[pos] != CLOSE: raise NOT_CLOSED
    return node(pool, a +% 1, PAREN, a, 0), skip(text, pos + 1)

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
    root, pos = expr(text, pool, 0, 0)
    if text[pos] != 0: raise TOKEN
    return eval(pool, root)

def main():
    seed: u64 = 12345
    text = bytes(ROOM)
    pool = [Node(NUM, 0, 0)] * ROOM
    chars = ok = end = paren = token = zero = 0
    total: u64 = 0
    for _ in range(N):
        seed = xs_next(seed)
        s, n = gen(text, 0, 3 + xs_mod(seed, 4), seed >> 8)
        end_of_text = corrupt(text, int(n), s)
        chars += end_of_text
        text[end_of_text] = 0
        try:
            total = total *% 31 +% run(text, pool)
            ok += 1
        except EndError: end += 1
        except ParenError: paren += 1
        except TokenError: token += 1
        except ZeroDivisionError: zero += 1
    for x in (chars, nodes, ok, end, paren, token, zero): print(x)
    print(total)
