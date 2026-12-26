# BAD MESSAGE: nonsense suggestions. For a one-letter name every other one-letter name has distance 1.
# expected: hint: use 'self.x' (the class has a field x)
# actual:   'x' is not defined; hint: did you mean 'P'?
# Also: self -> 'set', Math -> 'hash', exec -> 'exit', c -> 'a', a method called without self: a() -> did you mean 'A'?
class P:
    x: int = 0
    def get(self): return x
print(P().get())
