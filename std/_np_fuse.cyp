# One loop for a whole expression of arrays. The compiler (check/fuse.rs) turns `3.0 * x * x + 2.0 * y * z` into a function with one loop that has all
# operations in it, so that there is one new array instead of one for each operation. The function asks the names of this file for the places of the elements.
from _np_core import *
from _np_kernel import *

extern "math.h" def __builtin_sqrt(x: float) -> float
extern "math.h" def __builtin_fabs(x: float) -> float
extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_ceil(x: float) -> float
extern "math.h" def __builtin_trunc(x: float) -> float
extern "math.h" def __builtin_rint(x: float) -> float

# The elements of a, repeated to the shape `full`: do they lie one after another?
def in_line(a, full) -> bool: return lies(full, spread(a, full))
# Does the result of an operation on this array alone lie in the order of the rows, too? Not for a transposed array: its order in memory stays.
def by_rows(a) -> bool:
    if plain(a): return True
    s, t = ints(a.shape), ints(a._s)
    last = 1 << 62
    for i in range(len(s)):
        if s[i] == 1: continue
        d = abs(t[i])
        if d > last: return False
        last = d
    return True

# Do two arrays have the same list? Never, when their elements have different types.
def shares(a, t) -> bool:
    m = same(zero_of(a._d), zero_of(t._d))
    if isinstance(m, Yes): return a._d is t._d
    else: return False
# Is a the same part of the same list as t, or nothing of that list?
def apart(a, t) -> bool:
    if not shares(a, t): return True
    return a._o == t._o and ints(a.shape) == ints(t.shape) and ints(a._s) == ints(t._s)

PART = 1024             # about as many elements are calculated at a time when an array has to be repeated or gathered
# A walk over an array of shape s in pieces: some neighbours along dimension d with everything behind it, so that many arrays that are repeated
# to this shape have their elements side by side in a piece.
class Walk:
    s: list[int]
    d: int = 0
    r: int = 1                  # elements behind one step of dimension d
    c: int = 1                  # steps of it in one piece
    at: list[int] = []          # the present piece: the place in dimensions 0 .. d
    now: int = 0                # and its steps of dimension d
    lo: int = 0                 # its first element
    n: int = 0                  # its number of elements
    left: bool = True
    def __init__(self, s: list[int]):
        self.s = s
        self.d = len(s) - 1
        while self.d > 0 and self.r * s[self.d] < PART // 16:
            self.r *= s[self.d]
            self.d -= 1
        whole = s[self.d] * self.r <= 4 * PART
        self.c = s[self.d] if whole else max(PART // max(self.r, 1), 1)
        self.at = [0] * (self.d + 1)
        self.left = 0 not in s
    # Goes to the next piece, the first time to the first one. False: there is none
    def more(self) -> bool:
        if not self.left: return False
        d = self.d
        if self.n > 0:
            self.lo += self.n
            self.at[d] += self.now
            while self.at[d] == self.s[d]:
                if d == 0:
                    self.left = False
                    return False
                self.at[d] = 0
                d -= 1
                self.at[d] += 1
        self.now = min(self.c, self.s[self.d] - self.at[self.d])
        self.n = self.now * self.r
        return True

# One array of the expression on this walk: the elements of the present piece are y[q], y[q + 1] ...
class Leaf[T]:
    y: list[T]
    q: int
    x: list[T]
    o: int
    t: list[int]                # its distances for the shape of the walk
    direct: bool                # the elements of a piece lie side by side in x
    last: int = -1              # the place and the steps of the piece that is in y
    size: int = 0
    def step(self, w: Walk):
        p = self.o
        for i in range(w.d + 1): p += w.at[i] * self.t[i]
        if self.direct: self.q = p
        elif p != self.last or w.now != self.size:
            _lay(self.y, 0, self.x, p, w.s, self.t, w.d, w.now, w.r)
            self.last, self.size = p, w.now
def leaf(a, full, w: Walk):
    t = ints(spread(a, full))
    direct = t[w.d] == w.r or w.s[w.d] == 1
    r = 1
    for i in range(len(t) - 1, w.d, -1):
        if t[i] != r and w.s[i] != 1: direct = False
        r *= w.s[i]
    return Leaf(a._d if direct else new(w.c * w.r, zero_of(a._d)), 0, a._d, a._o, t, direct)
# n steps of dimension k with the r elements behind each of them, from x[p] on, one after another into out
def _lay(out, o: int, x, p: int, s: list[int], t: list[int], k: int, n: int, r: int):
    if k == len(s) - 1:
        if t[k] == 0: fill_row(out, o, 1, x[p], n)
        else: copy_row(out, o, 1, x, p, t[k], n)
    elif t[k] == 0:
        # the same r elements n times: what is there already is copied, twice as much each time
        _lay(out, o, x, p, s, t, k + 1, s[k + 1], r // s[k + 1])
        have = r
        while have < n * r:
            m = min(have, n * r - have)
            copy_row(out, o + have, 1, out, o, 1, m)
            have += m
    else:
        for i in range(n): _lay(out, o + i * r, x, p + i * t[k], s, t, k + 1, s[k + 1], r // s[k + 1])

# Results on their way to the sum: b[at], b[at + 1] ... b[end - 1] are calculated and not added yet
class Flow[T]:
    b: list[T]
    at: int = 0
    end: int = 0
    # Are there less than n results? Then there is room for the next piece
    def wants(self, n: int) -> bool:
        have = self.end - self.at
        if have >= n: return False
        if self.at > 0:
            for i in range(have): self.b[i] = self.b[self.at + i]
            self.at, self.end = 0, have
        return True
    # The sum of the next n results
    def add(self, n: int) -> T:
        s = sum_float(self.b, self.at, 1, n)
        self.at += n
        return s
