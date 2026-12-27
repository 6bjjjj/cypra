# tasks call closures whose variables nobody changes, while the program counts with closures of its own
def adder(k: int):
    def add(x: int) -> int: return x + k
    return add
def limits(rows: list[list[int]]):
    n = len(rows)
    def inside(k: int) -> bool: return k < n and len(rows[k]) > 0
    return inside
def counter():
    n = 0
    def up() -> int:
        nonlocal n
        n += 1
        return n
    return up
def twice(f):
    def w(x: int) -> int: return f(f(x))
    return w
@twice
def inc(x: int) -> int: return x + 1
ADD = adder(3)
INSIDE = limits([[1], [2, 3]])
UP = counter()
def work(k: int) -> int: return ADD(k) * 10 + inc(k) + (1 if INSIDE(k) else 0)
def main():
    ts = [spawn work(k) for k in range(4)]
    up = counter()
    for _ in range(5): up()
    UP()
    print([t.join() for t in ts], up(), UP())
main()
