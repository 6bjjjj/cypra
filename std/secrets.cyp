# Random numbers for passwords, keys and tokens, from the secure generator of the system, like Python's secrets.
#
#     import secrets
#     print(secrets.token_hex(16), secrets.token_urlsafe(), secrets.choice(["a", "b"]), secrets.randbelow(100))

import base64 as _base64, hmac as _hmac, os as _os

extern def cys_random_u64() -> int threadsafe

DEFAULT_ENTROPY = 32

def token_bytes(nbytes: int? = None) -> list[u8]: return _os.urandom(nbytes ?? DEFAULT_ENTROPY)
def token_hex(nbytes: int? = None) -> str: return token_bytes(nbytes).hex()
def token_urlsafe(nbytes: int? = None) -> str: return _base64.urlsafe_b64encode(token_bytes(nbytes)).decode().rstrip("=")
# A number from 0 to exclusive_upper_bound - 1; every one is equally likely
def randbelow(exclusive_upper_bound: int) -> int:
    if exclusive_upper_bound <= 0: raise ValueError("Upper bound must be positive.")
    limit = 9223372036854775807 - 9223372036854775807 % exclusive_upper_bound
    while True:
        r = cys_random_u64() & 9223372036854775807
        if r < limit: return r % exclusive_upper_bound
def randbits(k: int) -> int:
    if k < 0: raise ValueError("number of bits must be non-negative")
    if k > 63: raise OverflowError("an int has 63 bits: use token_bytes()")
    return cys_random_u64() >> 0 & (1 << k) - 1 if k < 63 else cys_random_u64() & 9223372036854775807
def choice(sequence):
    if len(sequence) == 0: raise IndexError("Cannot choose from an empty sequence")
    return sequence[randbelow(len(sequence))]
def compare_digest(a, b) -> bool: return _hmac.compare_digest(a, b)
# The functions of random.Random with secure numbers
class SystemRandom:
    def random(self) -> float: return float(cys_random_u64() >> 11 & 0x1FFFFFFFFFFFFF) * 1.1102230246251565e-16
    def randrange(self, start: int, stop: int? = None, step: int = 1) -> int:
        a, b = (0, start) if stop is None else (start, stop)
        n = (b - a + step - (1 if step > 0 else -1)) // step
        if n <= 0: raise ValueError(f"empty range in randrange({a}, {b})")
        return a + step * randbelow(n)
    def randint(self, a: int, b: int) -> int: return self.randrange(a, b + 1)
    def uniform(self, a: float, b: float) -> float: return a + (b - a) * self.random()
    def choice(self, seq): return choice(seq)
    def shuffle(self, x):
        for i in range(len(x) - 1, 0, -1):
            j = randbelow(i + 1)
            x[i], x[j] = x[j], x[i]
    def sample(self, population, k: int):
        xs = list(population)
        if k < 0 or k > len(xs): raise ValueError("Sample larger than population or is negative")
        self.shuffle(xs)
        return xs[:k]
