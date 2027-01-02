# Pseudo-random numbers, the same as Python's: the Mersenne Twister MT19937 with Python's seeding and Python's algorithms, so
# that a seed gives the numbers of CPython 3.12 to the last bit. Not for passwords or keys: use SystemRandom or os.urandom.
#
#   import random
#   random.seed(42)
#   print(random.random(), random.randint(1, 6), random.choice("abc"))      # 0.6394267984578837 1 c, as in Python
#   rng = random.Random("a seed");  print(rng.sample(range(10), 3), rng.gauss(0, 1))
#
# Seeds are None (the operating system's entropy), an int of any size and sign (also a bigint.BigInt), a float, a str or bytes
# (version 2, hashed with sha512; version=1 gives Python's old hash). random() has 53 bits; integers come from getrandbits()
# through _randbelow, without modulo bias, and the sequences, choices and distributions use Python's algorithms, so that every
# call consumes the same words of the generator as in Python. randrange and randint take BigInts too.
#
# The functions of the module share one generator, seeded at start from the operating system. Code started with `parallel` or
# `spawn` cannot use it, which the compiler checks: give each task its own Random(seed), for example Random(seed + i) in
# iteration i, and the results do not depend on the number of threads.
#
# Differences from Python: getrandbits returns an int, so a result of 64 bits or more raises OverflowError (next_u64() gives all
# 64 bits, and BigInt.from_bytes(randbytes(n), "little") equals getrandbits(8 * n)). getstate() returns (3, a list of 625 ints,
# gauss_next) instead of tuples. triangular(a, a, mode) gives a float where Python returns a as it is. A subclass that overrides
# random() alone still gets integers from getrandbits().

import _libm as _m
from math import lgamma as _lgamma
import hashlib

extern def cys_random_u64() -> int threadsafe

class Random:
    VERSION: int = 3            # of the state of getstate()
    gauss_next: float? = None   # the second value of the last pair of gauss()
    _mt: list[u32] = []         # the state of the generator: 624 words, as in getstate()
    _out: list[u32] = []        # the tempered words of the state: the next outputs are _out[_i:]
    _i: int = 624               # words of the state used up; 624 means twist first
    _os: bool = False           # SystemRandom: every word comes from the operating system

    def __init__(self, x=None):
        self._mt = [u32(0)] * 624
        self._out = [u32(0)] * 624
        self.seed(x)

    # Starts the sequence again. None takes the entropy of the operating system; see the top of the file for the other seeds.
    def seed(self, a=None, version: int = 2):
        if self._os: return
        if a is None: self._seed_os()
        else: self._seed(a, version)
        self.gauss_next = None
    def _seed(self, a, version: int):
        if isinstance(a, str) or isinstance(a, list[u8]):
            if version == 1:
                # Python 2's hash of the text, which Python keeps for old sequences
                x: u64 = 0
                if isinstance(a, str):
                    if len(a) > 0: x = u64(ord(a[0])) << 7
                    for c in a: x = 1000003 *% x ^ u64(ord(c))
                else:
                    if len(a) > 0: x = u64(a[0]) << 7
                    for c in a: x = 1000003 *% x ^ u64(c)
                self._init_by_array(_words64(x ^ u64(len(a))))
            else:
                data: list[u8] = []
                if isinstance(a, str): data = a.encode()
                else: data = a
                self._init_by_array(_words_of_bytes(data + hashlib.sha512(data).digest()))
        elif isinstance(a, bool): self._init_by_array(_words64(u64(int(a))))
        elif isinstance(a, int): self._init_by_array(_words64(_magnitude(a)))
        elif isinstance(a, u64): self._init_by_array(_words64(a))
        elif isinstance(a, i8) or isinstance(a, i16) or isinstance(a, i32) or isinstance(a, u8) or isinstance(a, u16) or isinstance(a, u32):
            self._init_by_array(_words64(_magnitude(int(a))))
        elif isinstance(a, float): self._init_by_array(_words64(_float_hash(a)))
        else:
            # an integer of any size, such as a bigint.BigInt: its magnitude in words of 32 bits, the lowest first
            n = abs(a)
            words = max(1, (n.bit_length() + 31) // 32)
            b = n.to_bytes(4 * words, "little")
            self._init_by_array([u32(b[4 * i]) | u32(b[4 * i + 1]) << 8 | u32(b[4 * i + 2]) << 16 | u32(b[4 * i + 3]) << 24 for i in range(words)])
    def _seed_os(self):
        key: list[u32] = []
        for _ in range(312):
            v = cys_random_u64()
            key.append(u32(v & 0xFFFFFFFF))
            key.append(u32(v >> 32 & 0xFFFFFFFF))
        self._init_by_array(key)
    # The initialisation of Matsumoto and Nishimura (2002) that Python uses for every seed
    def _init_by_array(self, key: list[u32]):
        mt = self._mt
        x: u32 = 19650218
        for i in range(624):
            mt[i] = x
            x = 1812433253 *% (x ^ x >> 30) +% u32(i + 1)
        n = len(key)
        i = 1
        j = 0
        for _ in range(max(624, n)):
            mt[i] = (mt[i] ^ (mt[i - 1] ^ mt[i - 1] >> 30) *% 1664525) +% key[j] +% u32(j & 0xFFFFFFFF)
            i += 1
            j += 1
            if i >= 624:
                mt[0] = mt[623]
                i = 1
            if j >= n: j = 0
        for _ in range(623):
            mt[i] = (mt[i] ^ (mt[i - 1] ^ mt[i - 1] >> 30) *% 1566083941) -% u32(i)
            i += 1
            if i >= 624:
                mt[0] = mt[623]
                i = 1
        mt[0] = 0x80000000
        self._i = 624

    # The next 624 words: the twist of MT19937, then the tempering of all of them at once
    @noinline
    def _refill(self):
        m = self._mt
        for i in range(227):
            y = m[i] & 0x80000000 | m[i + 1] & 0x7FFFFFFF
            m[i] = m[i + 397] ^ y >> 1 ^ (0 -% (y & 1) & 0x9908B0DF)
        for i in range(227, 623):
            y = m[i] & 0x80000000 | m[i + 1] & 0x7FFFFFFF
            m[i] = m[i - 227] ^ y >> 1 ^ (0 -% (y & 1) & 0x9908B0DF)
        y = m[623] & 0x80000000 | m[0] & 0x7FFFFFFF
        m[623] = m[396] ^ y >> 1 ^ (0 -% (y & 1) & 0x9908B0DF)
        self._temper()
        self._i = 0
    def _temper(self):
        m = self._mt
        o = self._out
        for i in range(624):
            z = m[i]
            z ^= z >> 11
            z ^= z << 7 & 0x9D2C5680
            z ^= z << 15 & 0xEFC60000
            o[i] = z ^ z >> 18
    # The next 32 random bits
    @inline
    def _next(self) -> u32:
        i = self._i
        if i < 624:
            self._i = i + 1
            return self._out[i]
        return self._word()
    @noinline
    def _word(self) -> u32:
        if self._os: return u32(cys_random_u64() & 0xFFFFFFFF)
        self._refill()
        self._i = 1
        return self._out[0]

    # A float in [0, 1) with 53 random bits: 27 from one word and 26 from the next
    @inline
    def random(self) -> float:
        i = self._i
        if i < 623:
            o = self._out
            self._i = i + 2
            return float(u64(o[i] >> 5) << 26 | u64(o[i + 1] >> 6)) * 1.1102230246251565e-16
        return self._random2()
    @noinline
    def _random2(self) -> float:
        if self._os: return float(cys_random_u64() >> 11 & 0x1FFFFFFFFFFFFF) * 1.1102230246251565e-16
        a = self._next() >> 5
        return float(u64(a) << 26 | u64(self._next() >> 6)) * 1.1102230246251565e-16

    # An int of k random bits: one word for k <= 32, else words from the lowest bits up as in Python
    def getrandbits(self, k: int) -> int:
        if k <= 32:
            if k <= 0:
                if k == 0: return 0
                raise ValueError("number of bits must be non-negative")
            return int(self._next() >> 32 - k)
        lo = self._next()
        hi = self._next()
        if k < 64: return int(u64(hi >> 64 - k) << 32 | u64(lo))
        rest = k - 64
        high: u32 = 0
        while rest > 0:
            w = self._next()
            high |= w >> 32 - rest if rest < 32 else w
            rest -= 32
        if high != 0 or hi >> 31 != 0: raise OverflowError(f"getrandbits({k}) is too large for an int this time: next_u64() gives 64 bits, randbytes() more")
        return int(u64(hi) << 32 | u64(lo))
    # The 64 bits of getrandbits(64), as a u64
    def next_u64(self) -> u64:
        lo = self._next()
        return u64(self._next()) << 32 | u64(lo)
    # n random bytes: those of getrandbits(8 * n), the lowest first
    def randbytes(self, n: int) -> list[u8]:
        if n < 0: raise ValueError("number of bits must be non-negative")
        out: list[u8] = [0] * n
        full = n >> 2
        for i in range(full):
            w = self._next()
            out[4 * i] = u8(w & 255)
            out[4 * i + 1] = u8(w >> 8 & 255)
            out[4 * i + 2] = u8(w >> 16 & 255)
            out[4 * i + 3] = u8(w >> 24)
        rest = n & 3
        if rest > 0:
            w = self._next() >> 32 - 8 * rest
            for b in range(rest): out[4 * full + b] = u8(w >> 8 * b & 255)
        return out

    # An int in [0, n) for n > 0 (an int or a BigInt): getrandbits(n.bit_length()) until it is below n
    def _randbelow(self, n):
        if isinstance(n, int): return self._below(n)
        else: return self._below_big(n)
    @inline
    def _below(self, n: int) -> int:
        if n <= 0xFFFFFFFF:
            s = 32 - n.bit_length()
            while True:
                r = int(self._next() >> s)
                if r < n: return r
        return self._below_wide(n)
    @noinline
    def _below_wide(self, n: int) -> int:
        s = 64 - n.bit_length()
        while True:
            lo = self._next()
            r = int(u64(self._next() >> s) << 32 | u64(lo))
            if r < n: return r
    # The same for a width of up to 2**64 - 1 (0 stands for 2**64)
    def _below64(self, n: u64) -> u64:
        if n != 0 and n >> 63 == 0: return u64(self._below(int(n)))
        while True:
            lo = self._next()
            hi = self._next()
            if n == 0:
                if self._next() >> 31 == 0: return u64(hi) << 32 | u64(lo)
            else:
                r = u64(hi) << 32 | u64(lo)
                if r < n: return r
    def _below_big(self, n):
        k = n.bit_length()
        words: list[u32] = []
        while True:
            words.clear()
            rest = k
            while rest > 0:
                w = self._next()
                words.append(w >> 32 - rest if rest < 32 else w)
                rest -= 32
            r = n - n
            for w in reversed(words): r = r << 32 | int(w)
            if r < n: return r

    # An element of range(start, stop, step), or of range(start); ints or BigInts
    def randrange(self, start, stop=None, step: int = 1):
        if stop is None:
            if step != 1: raise TypeError("Missing a non-None stop argument")
            if start > 0: return self._randbelow(start)
            raise ValueError("empty range for randrange()")
        else: return self._randrange(start, stop, step)
    def _randrange(self, start, stop, step: int):
        if step == 1:
            if isinstance(start, int) and isinstance(stop, int):
                if stop > start:
                    if start > -0x4000000000000000 and stop <= 0x4000000000000000: return start + self._below(stop - start)
                    return _signed(_unsigned(start) +% self._below64(_unsigned(stop) -% _unsigned(start)))
                raise ValueError(f"empty range in randrange({start}, {stop})")
            else:
                width = stop - start
                if width > 0: return start + self._randbelow(width)
                raise ValueError(f"empty range in randrange({start}, {stop})")
        width = stop - start
        if step > 0: n = (width + step - 1) // step
        elif step < 0: n = (width + step + 1) // step
        else: raise ValueError("zero step for randrange()")
        if n <= 0: raise ValueError(f"empty range in randrange({start}, {stop}, {step})")
        return start + step * self._randbelow(n)
    # An integer from a to b, both included
    def randint(self, a, b):
        if isinstance(a, int) and isinstance(b, int):
            if b >= a:
                if a >= -0x4000000000000000 and b < 0x4000000000000000: return a + self._below(b - a + 1)
                return _signed(_unsigned(a) +% self._below64(_unsigned(b) -% _unsigned(a) +% 1))
            raise ValueError(f"empty range in randrange({a}, {b + 1})")
        else: return self.randrange(a, b + 1)

    # One element of a list, str or tuple
    def choice(self, seq):
        n = len(seq)
        if n == 0: raise IndexError("Cannot choose from an empty sequence")
        if isinstance(seq, tuple): return list(seq)[self._below(n)]
        else: return seq[self._below(n)]
    # Shuffles a list in place, from the end as in Python
    def shuffle(self, x):
        i = len(x) - 1
        if i <= 0: return       # nothing to draw, as in Python
        if i >= 0xFFFFFFFF:
            while i > 0:
                j = self._below(i + 1)
                x[i], x[j] = x[j], x[i]
                i -= 1
            return
        # Each word is one draw of _below(i + 1). Without branches on the draws: a rejected one swaps x[i] with itself and
        # i stays, which takes the same words as Python's loop but keeps the processor from guessing wrong at every rejection.
        # The shift for i + 1 changes only where i + 1 falls below a power of two (low).
        o = self._out
        p = self._i
        bits = (i + 1).bit_length()
        s = 32 - bits
        low = 1 << bits - 1
        while i > 0:
            if p < 624:
                w = o[p]
                p += 1
            else:
                self._i = p
                w = self._word()
                p = self._i
            j = int(w >> s)
            ok = j <= i
            k = j if ok else i
            x[i], x[k] = x[k], x[i]
            i -= int(ok)
            if i < low - 1:
                s += 1
                low >>= 1
        self._i = p
    # k different positions of population (a list, str, tuple or range), in the order they were chosen. counts repeats
    # each element: sample(["a", "b"], 3, counts=[2, 5]) samples from ["a", "a", "b", "b", "b", "b", "b"].
    def sample(self, population, k: int, *, counts=None):
        if isinstance(population, set) or isinstance(population, dict):
            raise TypeError("Population must be a sequence.  For dicts or sets, use sorted(d).")
        elif isinstance(population, tuple): return self.sample(list(population), k, counts=counts)
        elif counts is not None:
            cum = _accumulate(counts)
            if len(cum) != len(population): raise ValueError("The number of counts does not match the population")
            total = cum.pop() if cum else 0
            if isinstance(total, int):
                if total < 0: raise ValueError("Counts must be non-negative")
                return [population[_bisect(cum, s, len(cum))] for s in self._sample_range(total, k)]
            else: raise TypeError("Counts must be integers")
        else:
            n = len(population)
            if not 0 <= k <= n: raise ValueError("Sample larger than population or is negative")
            if n <= _setsize(k):
                # the not yet chosen ones are pool[:n - i]
                pool = list(population)
                result = pool[:k]
                for i in range(k):
                    j = self._below(n - i)
                    result[i] = pool[j]
                    pool[j] = pool[n - i - 1]
                return result
            chosen: set[int] = set()
            result = [population[0]] * k
            for i in range(k):
                j = self._below(n)
                while j in chosen: j = self._below(n)
                chosen.add(j)
                result[i] = population[j]
            return result
    # sample(range(n), k) without a list of n numbers where Python does without one
    def _sample_range(self, n: int, k: int) -> list[int]:
        if not 0 <= k <= n: raise ValueError("Sample larger than population or is negative")
        result = [0] * k
        if n <= _setsize(k):
            pool = list(range(n))
            for i in range(k):
                j = self._below(n - i)
                result[i] = pool[j]
                pool[j] = pool[n - i - 1]
            return result
        chosen: set[int] = set()
        for i in range(k):
            j = self._below(n)
            while j in chosen: j = self._below(n)
            chosen.add(j)
            result[i] = j
        return result
    # k elements with replacement, with relative weights or cumulative weights (ints or floats)
    def choices(self, population, weights=None, *, cum_weights=None, k: int = 1):
        if isinstance(population, tuple): return self.choices(list(population), weights, cum_weights=cum_weights, k=k)
        elif cum_weights is None:
            if weights is None:
                n = float(len(population))
                return [population[int(self.random() * n)] for _ in range(k)]       # int() is floor() for numbers >= 0
            else: return self._choices(population, _accumulate(weights), k)
        elif weights is not None: raise TypeError("Cannot specify both weights and cumulative weights")
        else: return self._choices(population, cum_weights, k)
    def _choices(self, population, cum, k: int):
        n = len(population)
        if len(cum) != n: raise ValueError("The number of weights does not match the population")
        total = cum[-1] + 0.0
        if total <= 0.0: raise ValueError("Total of weights must be greater than zero")
        if total - total != 0.0: raise ValueError("Total of weights must be finite")
        hi = n - 1
        return [population[_bisect(cum, self.random() * total, hi)] for _ in range(k)]

    # Uniform in [a, b], or [a, b) depending on rounding
    def uniform(self, a, b) -> float: return a + (b - a) * self.random()
    def triangular(self, low=0.0, high=1.0, mode=None) -> float:
        u = self.random()
        c = 0.5
        if mode is not None:
            if high - low == 0: return low
            c = (mode - low) / (high - low)
        if u > c: return high + (low - high) * _m.sqrt((1.0 - u) * (1.0 - c))
        return low + (high - low) * _m.sqrt(u * c)
    # Normal distribution: Kinderman and Monahan's method
    def normalvariate(self, mu: float = 0.0, sigma: float = 1.0) -> float:
        while True:
            u1 = self.random()
            u2 = 1.0 - self.random()
            z = 1.7155277699214135 * (u1 - 0.5) / u2
            if z * z / 4.0 <= -_m.log(u2): return mu + z * sigma
    # Normal distribution: Box and Muller's method, which gives two values; the second is kept for the next call
    def gauss(self, mu: float = 0.0, sigma: float = 1.0) -> float:
        z = self.gauss_next
        self.gauss_next = None
        if z is None:
            u1 = 0.0
            u2 = 0.0
            i = self._i
            if i <= 620:
                # the four words of the two random() at once
                o = self._out
                self._i = i + 4
                u1 = float(u64(o[i] >> 5) << 26 | u64(o[i + 1] >> 6)) * 1.1102230246251565e-16
                u2 = float(u64(o[i + 2] >> 5) << 26 | u64(o[i + 3] >> 6)) * 1.1102230246251565e-16
            else:
                u1 = self.random()
                u2 = self.random()
            x2pi = u1 * 6.283185307179586
            g2rad = _m.sqrt(-2.0 * _m.log(1.0 - u2))
            self.gauss_next = _m.sin(x2pi) * g2rad
            return mu + _m.cos(x2pi) * g2rad * sigma
        return mu + z * sigma
    def lognormvariate(self, mu: float = 0.0, sigma: float = 1.0) -> float: return _m.exp(self.normalvariate(mu, sigma))
    # Waiting times with mean 1 / lambd
    def expovariate(self, lambd: float = 1.0) -> float:
        u = self.random()
        if lambd == 0.0: raise ZeroDivisionError("float division by zero")
        return -_m.log(1.0 - u) / lambd
    # Angles around mu with concentration kappa, in [0, 2 pi)
    def vonmisesvariate(self, mu: float, kappa: float) -> float:
        if kappa <= 1e-6: return 6.283185307179586 * self.random()
        s = 0.5 / kappa
        r = s + _m.sqrt(1.0 + s * s)
        z = 0.0
        while True:
            u1 = self.random()
            z = _m.cos(3.141592653589793 * u1)
            d = z / (r + z)
            u2 = self.random()
            if u2 < 1.0 - d * d or u2 <= (1.0 - d) * _m.exp(d): break
        q = 1.0 / r
        f = (q + z) / (1.0 + q * z)
        if self.random() > 0.5: return (mu + _m.acos(f)) % 6.283185307179586
        return (mu - _m.acos(f)) % 6.283185307179586
    # Mean alpha * beta: Cheng's method for alpha > 1, algorithm GS of Kennedy and Gentle below 1
    def gammavariate(self, alpha: float, beta: float) -> float:
        if alpha <= 0.0 or beta <= 0.0: raise ValueError("gammavariate: alpha and beta must be > 0.0")
        if alpha > 1.0:
            ainv = _m.sqrt(2.0 * alpha - 1.0)
            bbb = alpha - 1.3862943611198906
            ccc = alpha + ainv
            while True:
                u1 = self.random()
                if not 1e-7 < u1 < 0.9999999: continue
                u2 = 1.0 - self.random()
                v = _m.log(u1 / (1.0 - u1)) / ainv
                x = alpha * _m.exp(v)
                z = u1 * u1 * u2
                r = bbb + ccc * v - x
                if r + 2.504077396776274 - 4.5 * z >= 0.0 or r >= _m.log(z): return x * beta
        elif alpha == 1.0: return -_m.log(1.0 - self.random()) * beta
        else:
            while True:
                u = self.random()
                b = (2.718281828459045 + alpha) / 2.718281828459045
                p = b * u
                x = _pow(p, 1.0 / alpha) if p <= 1.0 else -_m.log((b - p) / alpha)
                u1 = self.random()
                if p > 1.0:
                    if u1 <= _pow(x, alpha - 1.0): return x * beta
                elif u1 <= _m.exp(-x): return x * beta
    def betavariate(self, alpha: float, beta: float) -> float:
        y = self.gammavariate(alpha, 1.0)
        if y != 0.0: return y / (y + self.gammavariate(beta, 1.0))
        return 0.0
    def paretovariate(self, alpha: float) -> float:
        u = 1.0 - self.random()
        if alpha == 0.0: raise ZeroDivisionError("float division by zero")
        return _pow(u, -1.0 / alpha)
    def weibullvariate(self, alpha: float, beta: float) -> float:
        u = 1.0 - self.random()
        if beta == 0.0: raise ZeroDivisionError("float division by zero")
        return alpha * _pow(-_m.log(u), 1.0 / beta)
    # The number of successes in n trials with probability p: Devroye's geometric method for n * p < 10, else Hörmann's BTRS
    def binomialvariate(self, n: int = 1, p: float = 0.5) -> int:
        if n < 0: raise ValueError("n must be non-negative")
        if p <= 0.0 or p >= 1.0:
            if p == 0.0: return 0
            if p == 1.0: return n
            raise ValueError("p must be in the range 0.0 <= p <= 1.0")
        if n == 1: return 1 if self.random() < p else 0
        if p > 0.5: return n - self.binomialvariate(n, 1.0 - p)
        if float(n) * p < 10.0:
            x = 0
            y = 0
            c = _m.log2(1.0 - p)
            if c == 0.0: return x
            while True:
                y += int(_m.floor(_log2(self.random()) / c)) + 1
                if y > n: return x
                x += 1
        spq = _m.sqrt(float(n) * p * (1.0 - p))
        b = 1.15 + 2.53 * spq
        a = -0.0873 + 0.0248 * b + 0.01 * p
        c = float(n) * p + 0.5
        vr = 0.92 - 4.2 / b
        setup = False
        alpha = 0.0
        lpq = 0.0
        m = 0
        h = 0.0
        while True:
            u = self.random() - 0.5
            us = 0.5 - abs(u)
            kf = _m.floor((2.0 * a / us + b) * u + c)
            if kf < 0.0 or kf > float(n): continue
            k = int(kf)
            v = self.random()
            if us >= 0.07 and v <= vr: return k
            if not setup:
                alpha = (2.83 + 5.1 / b) * spq
                lpq = _log(p / (1.0 - p))
                m = int(_m.floor(float(n + 1) * p))
                h = _lgamma(float(m + 1)) + _lgamma(float(n - m + 1))
                setup = True
            v *= alpha / (a / (us * us) + b)
            if _log(v) <= h - _lgamma(float(k + 1)) - _lgamma(float(n - k + 1)) + float(k - m) * lpq: return k

    # (3, the 624 words and the position in them, gauss_next): setstate() continues from there
    def getstate(self) -> (int, list[int], float?):
        if self._os: raise NotImplementedError("System entropy source does not have state.")
        s = [int(w) for w in self._mt]
        s.append(self._i)
        return (3, s, self.gauss_next)
    def setstate(self, state: (int, list[int], float?)):
        if self._os: raise NotImplementedError("System entropy source does not have state.")
        version, words, after = state
        if version != 3 and version != 2: raise ValueError(f"state with version {version} passed to Random.setstate() of version 3")
        self.gauss_next = after
        if len(words) != 625: raise ValueError("state vector is the wrong size")
        new: list[u32] = []
        for x in words[:624]:
            if version == 2: x %= 4294967296
            if x < 0: raise OverflowError("can't convert negative int to unsigned")
            if x > 0xFFFFFFFF: raise OverflowError("Python int too large to convert to C unsigned long")
            new.append(u32(x))
        index = words[624] % 4294967296 if version == 2 else words[624]
        if index < 0 or index > 624: raise ValueError("invalid state")
        for i in range(624): self._mt[i] = new[i]
        self._i = index
        self._temper()

# Random numbers from the operating system's generator, which cannot be seeded or repeated; for keys and passwords.
class SystemRandom(Random):
    def __init__(self, x=None):
        super().__init__(0)        # a cheap seed for the state, which stays unused
        self._os = True

# The magnitude of an int as an unsigned number (abs(-2**63) does not fit in an int)
def _magnitude(x: int) -> u64: return u64(x) if x >= 0 else u64(-(x + 1)) + 1
# The bits of an int as an unsigned number, and back
def _unsigned(x: int) -> u64: return u64(x) if x >= 0 else u64(x & 0x7FFFFFFFFFFFFFFF) | 0x8000000000000000
def _signed(x: u64) -> int: return int(x) if x >> 63 == 0 else -1 - int(~x)
# The key of an unsigned number: its words of 32 bits, the lowest first
def _words64(x: u64) -> list[u32]: return [u32(x & 0xFFFFFFFF), u32(x >> 32)] if x >> 32 != 0 else [u32(x)]
# The key of int.from_bytes(b, "big")
def _words_of_bytes(b: list[u8]) -> list[u32]:
    start = 0
    while start < len(b) and b[start] == 0: start += 1
    key: list[u32] = []
    end = len(b)
    while end > start:
        w: u32 = 0
        for x in b[max(end - 4, start):end]: w = w << 8 | u32(x)
        key.append(w)
        end -= 4
    if not key: key.append(0)
    return key
# Python's hash of a float, as the unsigned number that seeds the generator: the value modulo 2**61 - 1, with the sign
def _float_hash(v: float) -> u64:
    if v - v != 0.0:
        if v != v: return 0       # Python hashes the object of a nan, so that such a seed is not repeatable there either
        return 314159 if v > 0.0 else 0 -% u64(314159)
    if v == 0.0: return 0
    e = int(_m.ilogb(v)) + 1
    m = _m.ldexp(abs(v), i32(-e))
    mod: u64 = 0x1FFFFFFFFFFFFFFF
    x: u64 = 0
    while m != 0.0:
        x = x << 28 & mod | x >> 33
        m *= 268435456.0
        e -= 28
        y = u64(m)
        m -= float(y)
        x += y
        if x >= mod: x -= mod
    e = e % 61 if e >= 0 else 60 - (-1 - e) % 61
    x = x << e & mod | x >> 61 - e
    if v < 0.0: x = 0 -% x
    return 0xFFFFFFFFFFFFFFFE if x == 0xFFFFFFFFFFFFFFFF else x
# The size from which sample() keeps a set of the chosen positions rather than a copy of the population
def _setsize(k: int) -> int:
    if k <= 5: return 21
    x = _m.log(float(k * 3)) / 1.3862943611198906
    e = int(x)
    if float(e) < x: e += 1
    return 21 + 4 ** e
# itertools.accumulate: the running sums
def _accumulate(xs):
    out = [x for x in xs]
    for i in range(1, len(out)): out[i] = out[i - 1] + out[i]
    return out
# bisect.bisect_right(a, x, 0, hi)
def _bisect(a, x, hi: int) -> int:
    lo = 0
    while lo < hi:
        mid = (lo + hi) // 2
        if x < a[mid]: hi = mid
        else: lo = mid + 1
    return lo
# x ** y for floats with Python's special cases (CPython's float_pow); the rest comes from the C library, as in Python
def _pow(x: float, y: float) -> float:
    if y == 0.0: return 1.0
    if x != x: return x
    if y != y: return 1.0 if x == 1.0 else y
    if y - y != 0.0:
        if abs(x) == 1.0: return 1.0
        return abs(y) if (y > 0.0) == (abs(x) > 1.0) else 0.0
    odd = abs(y) % 2.0 == 1.0
    if x - x != 0.0:
        if y > 0.0: return x if odd else abs(x)
        return (-0.0 if x < 0.0 else 0.0) if odd else 0.0
    if x == 0.0:
        if y < 0.0: raise ZeroDivisionError("0.0 cannot be raised to a negative power")
        return x if odd else 0.0
    negate = False
    if x < 0.0:
        if y != _m.floor(y): raise ValueError("a negative number to a fractional power gives a complex number")
        x = -x
        negate = odd
    if x == 1.0: return -1.0 if negate else 1.0
    r = _m.pow(x, y)
    if r - r != 0.0: raise OverflowError("(34, 'Result too large')")
    return -r if negate else r
# math.log and math.log2, which raise for 0 as in Python
def _log(x: float) -> float:
    if x <= 0.0: raise ValueError("math domain error")
    return _m.log(x)
def _log2(x: float) -> float:
    if x <= 0.0: raise ValueError("math domain error")
    return _m.log2(x)


_inst = Random()

def seed(a=None, version: int = 2): _inst.seed(a, version)
def random() -> float: return _inst.random()
def getrandbits(k: int) -> int: return _inst.getrandbits(k)
def randbytes(n: int) -> list[u8]: return _inst.randbytes(n)
def randrange(start, stop=None, step: int = 1): return _inst.randrange(start, stop, step)
def randint(a, b): return _inst.randint(a, b)
def choice(seq): return _inst.choice(seq)
def choices(population, weights=None, *, cum_weights=None, k: int = 1): return _inst.choices(population, weights, cum_weights=cum_weights, k=k)
def sample(population, k: int, *, counts=None): return _inst.sample(population, k, counts=counts)
def shuffle(x): _inst.shuffle(x)
def uniform(a, b) -> float: return _inst.uniform(a, b)
def triangular(low=0.0, high=1.0, mode=None) -> float: return _inst.triangular(low, high, mode)
def gauss(mu: float = 0.0, sigma: float = 1.0) -> float: return _inst.gauss(mu, sigma)
def normalvariate(mu: float = 0.0, sigma: float = 1.0) -> float: return _inst.normalvariate(mu, sigma)
def lognormvariate(mu: float = 0.0, sigma: float = 1.0) -> float: return _inst.lognormvariate(mu, sigma)
def expovariate(lambd: float = 1.0) -> float: return _inst.expovariate(lambd)
def vonmisesvariate(mu: float, kappa: float) -> float: return _inst.vonmisesvariate(mu, kappa)
def gammavariate(alpha: float, beta: float) -> float: return _inst.gammavariate(alpha, beta)
def betavariate(alpha: float, beta: float) -> float: return _inst.betavariate(alpha, beta)
def paretovariate(alpha: float) -> float: return _inst.paretovariate(alpha)
def weibullvariate(alpha: float, beta: float) -> float: return _inst.weibullvariate(alpha, beta)
def binomialvariate(n: int = 1, p: float = 0.5) -> int: return _inst.binomialvariate(n, p)
def getstate() -> (int, list[int], float?): return _inst.getstate()
def setstate(state: (int, list[int], float?)): _inst.setstate(state)
