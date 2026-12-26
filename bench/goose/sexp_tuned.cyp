# nodes of 9 bytes in two lists, u32 links
#
# The trees as an arena: node i has a kind of one byte in one list, and a value and the link to the sibling before it in another. A symbol
# stays in the text, its node knows where.
from rng import xs_next, xs_mod
from hints import prefetch

N = 200000                               # BENCH_N
DEPTH = 4
PASSES = 4

SPACE: u8 = 32
OPEN: u8 = 40
CLOSE: u8 = 41
ZERO: u8 = 48
NINE: u8 = 57

# Kinds of nodes. All others are symbols: the number of their letters + 1, up to LONG, where the letters have to be counted again.
LIST, NUMBER, LONG = 0, 1, 255

struct Node:
    value: u32                           # a number, the place of a symbol in the text, or the last child of a list
    prev: u32                            # the sibling before this node; 0: there is none

# ---------------------------------------------------------------- generation

@inline
def add_symbol(text: list[u8], r: u64):
    for _ in range(3 + xs_mod(r, 12)):
        r = xs_next(r)
        text.append(u8(97 + xs_mod(r, 26)))

def add_number(text: list[u8], n: int):
    if n >= 10: add_number(text, n // 10)
    text.append(u8(ZERO + n % 10))

def generate(text: list[u8], depth: int, seed: u64) -> u64:
    r = xs_next(seed)
    if depth == 0 or xs_mod(r, 4) == 0:
        if xs_mod(r >> 8, 2) == 0: add_symbol(text, r)
        else: add_number(text, xs_mod(r >> 16, 100000))
        text.append(SPACE)
        return r
    text.append(OPEN)
    for _ in range(2 + xs_mod(r >> 24, 4)): r = generate(text, depth - 1, r)
    text.append(CLOSE)
    text.append(SPACE)
    return r

# ---------------------------------------------------------------- parsing and walking

@inline
def in_symbol(c: u8) -> bool: return c > CLOSE or c != SPACE and c != OPEN and c != CLOSE

class Forest:
    text: list[u8]
    kinds: list[u8] = [0]                # node 0 stands for "none"
    nodes: list[Node] = [Node(0, 0)]

    def __init__(self, text: list[u8]):
        self.text = text
        most = len(text) // 2 + 2        # a node has at least two characters; what is not used of this costs no memory
        self.kinds.reserve(most)
        self.nodes.reserve(most)

    @inline
    def skip_space(self, pos: int) -> int:
        while pos < len(self.text) and self.text[pos] == SPACE: pos += 1
        return pos

    # Parses the node at `pos` and returns the position behind it. The node is the last one of the lists then.
    def parse(self, pos: int, prev: u32) -> int:
        text = self.text
        assert pos >= 0
        pos = self.skip_space(pos)
        if pos >= len(text): raise ValueError("eof")
        c = text[pos]
        kind, value = LIST, 0
        if c == OPEN:
            pos = self.skip_space(pos + 1)
            while pos < len(text) and text[pos] != CLOSE:
                pos = self.skip_space(self.parse(pos, u32(value)))
                value = len(self.nodes) - 1
            if pos >= len(text): raise ValueError("unclosed")
            pos += 1
        elif ZERO <= c <= NINE:
            kind = NUMBER
            while pos < len(text) and ZERO <= (c := text[pos]) <= NINE:
                value = value * 10 + int(c) - ZERO
                pos += 1
        else:
            value = pos
            while pos < len(text) and in_symbol(text[pos]): pos += 1
            kind = min(pos - value + 1, LONG)
        self.kinds.append(u8(kind))
        self.nodes.append(Node(u32(value), prev))
        return pos

    def letters(self, start: int) -> int:
        end = start
        while end < len(self.text) and in_symbol(self.text[end]): end += 1
        return end - start

    # The sum over a chain of siblings. Numbers and symbols are too mixed for a branch to be predicted: both results are computed, and the
    # mask `symbol`, all ones or zero, takes the right one.
    def walk(self, i: u32, p: int) -> int:
        total = 0
        while i != 0:
            node, kind = self.nodes[i], int(self.kinds[i])
            value = int(node.value)
            if kind == LIST: total +%= 1 +% self.walk(node.value, p)
            else:
                size = kind - 1 if kind != LONG else self.letters(value)
                symbol = -(kind != NUMBER)
                total +%= ((value ^ p) & ~symbol) +% ((size +% int(self.text[value & symbol]) +% p) & symbol)
            i = node.prev
        return total

    # The sum over all trees. They lie one after the other, but each is walked backwards, which processors do not foresee: while one is
    # walked, the memory is asked for the next.
    def walk_all(self, trees: list[Tree], p: int) -> int:
        total = 0
        for t in range(len(trees)):
            if t + 2 < len(trees):
                a, b = trees[t + 1], trees[t + 2]
                for i in range(a.root, b.root + 8, 8): prefetch(self.nodes, i)
                for i in range(a.root, b.root + 64, 64): prefetch(self.kinds, i)
                for i in range(a.start, b.start, 64): prefetch(self.text, i)
            total +%= self.walk(trees[t].root, p)
        return total

struct Tree:
    root: u32
    start: u32                           # in the text

def main():
    text: list[u8] = []
    text.reserve(512 * N)                # a little more than it takes on average
    seed: u64 = 12345
    for _ in range(N): seed = generate(text, DEPTH, seed)

    forest = Forest(text)
    trees: list[Tree] = []
    error = ""
    try:
        pos = forest.skip_space(0)
        while pos < len(text):
            start = u32(pos)
            pos = forest.skip_space(forest.parse(pos, 0))
            trees.append(Tree(u32(len(forest.nodes) - 1), start))
    except ValueError as e: error = e.message

    total = 0
    for p in range(PASSES): total +%= forest.walk_all(trees, p)
    print(len(text), len(forest.nodes) - 1, len(trees), len(error), total, sep="\n")
