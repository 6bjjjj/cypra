# Complex numbers: literals, operators, widening of int and float, as in CPython
import sys
z = 3 + 4j
print(z, abs(z), z.real, z.imag, z.conjugate(), -z, +z, z * 1j, 2 * z, z - 1, 1 - z, z / 2, 1 / z, z ** 2, z ** 0.5, z == 3 + 4j, z != 3, 1J, 1e3j, .5j, 0j, -0j, 10_0j)
total = 0
for w in [1j, 2 + 1j, -3.5 + 0j]: total += w
print(total, sum([1j, 2 + 1j]), sum([z, z], 0j), max([1j, 3 + 0j], key=abs), sorted([3j, 1 + 0j, -2 + 0j], key=lambda w: (w.real, w.imag)))
def f(c: complex, n: int = 3) -> complex: return c * n
print(f(1) == 3, f(2.5) == 7.5, f(1j), f(z, 2))
cs: list[complex] = [1, 2.5, 3j]
print([c * 2 for c in cs] == [2, 5, 6j], complex(1), complex(1, 2), complex("1-2j"), complex(z), complex(1j, 1j), complex(True), complex())
print(isinstance(z, complex), isinstance(1.0, complex), type(z).__name__, bool(0j), bool(1j), hash(1 + 0j) == hash(1 + 0j))
print(f"{z} {z:.2f} {z!r:>12} {z:+.1e}", str(z), repr(z), "%s" % z, "{}".format(z))
d = {1j: "i", 1 + 0j: "one"}
print(d[1j], d[complex(1)], 1j in d, {0j, -0j}, (z, 1), [z])
def mandel(c: complex, most: int) -> int:
    z = 0j
    n = 0
    while abs(z) <= 2 and n < most:
        z = z ** 2 + c
        n += 1
    return n
print([mandel(complex(x / 4, y / 4), 100) for y in range(-2, 3) for x in range(-6, 3)])
def wrong(k: int) -> complex:
    if k == 0: return z / 0
    if k == 1: return 0j ** -1
    if k == 2: return complex("x")
    if k == 3: return complex(abs(1e308 + 1.5e308j))
    if k == 4: return (1e200 + 1j) ** 2
    return complex("1__0")
for k in range(6):
    try: print(wrong(k))
    except (ZeroDivisionError, ValueError, OverflowError) as e: print(type(e).__name__, e)
x = 1.5
x = x * 1j
print(x)
z += 1
z *= 2j
z -= 0.5
z /= 2
print(z, z if z else "zero", not 0j, z and 1j, 0j or 2j)
a, b = divmod(7, 2)
print(a + b * 1j, round(z.real, 1), int(z.real), [c.real for c in cs] == [1.0, 2.5, 0.0], any([0j]), all([1j, 1]))
import math
n = 8
roots = [math.cos(2 * math.pi * k / n) + 1j * math.sin(2 * math.pi * k / n) for k in range(n)]
print(["%.3f%+.3fj" % (r.real, r.imag) for r in roots], abs(sum(roots)) < 1e-9)
