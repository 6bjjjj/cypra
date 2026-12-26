import contextlib
import time

class Timer:
    def __init__(self, name):
        self.name = name
    def __enter__(self):
        print("start", self.name)
        return self
    def __exit__(self, exc_type, exc, tb):
        print("stop", self.name, exc_type is None)
        return False

with Timer("a") as t:
    print("inside", t.name)

try:
    with Timer("b"):
        raise ValueError("bad thing")
except ValueError as e:
    print("caught", e)

@contextlib.contextmanager
def tag(name):
    print(f"<{name}>")
    yield name.upper()
    print(f"</{name}>")

with tag("h1") as n:
    print("title", n)

@contextlib.contextmanager
def managed():
    print("open")
    try:
        yield 5
    finally:
        print("close")

try:
    with managed() as v:
        print(v)
        raise KeyError("x")
except KeyError as e:
    print("key", e)

with contextlib.suppress(ZeroDivisionError):
    print(1 / 0)
print("done")
