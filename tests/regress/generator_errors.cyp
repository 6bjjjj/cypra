# What the `finally` blocks of a generator raise while it is thrown away is reported and goes to nobody; close() passes it on.
from typing import Iterator
def bad() -> Iterator[int]:
    try: yield 1
    finally: raise KeyError("only reported")
def leaves() -> Iterator[int]:
    try: yield 1
    finally: raise SystemExit(3)
def stubborn() -> Iterator[int]:
    while True:
        try: yield 1
        except GeneratorExit: print("no")
for x in bad(): break
for x in leaves(): break
for x in stubborn(): break
def variable() -> int:
    g = bad()
    return next(g)
print(variable())
g = bad()
next(g)
try: g.close()
except KeyError as e: print("KeyError", e)
try:
    for x in bad(): raise ValueError("the first one")
except ValueError as e: print(e)
