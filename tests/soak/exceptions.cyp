# Exceptions, generators that are left in the middle, closures, context managers.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

class Mine(Exception):
    data: list[int]
    def __init__(self, n: int):
        super().__init__(f"mine {n}")
        self.data = [n] * 100
def deep(n: int) -> int:
    if n == 0: raise Mine(7)
    try: return deep(n - 1) + 1
    finally: n += 1
def numbers(n: int):
    text = "x" * 1000
    for i in range(n): yield i, text + str(i)
class Guard:
    log: list[str]
    def __init__(self, log: list[str]): self.log = log
    def __enter__(self) -> Guard:
        self.log.append("in")
        return self
    def __exit__(self): self.log.append("out")
def main():
    rounds = 0
    while go():
        n = 0
        for i in range(200):
            try: n += deep(i % 30)
            except Mine as e: n += len(e.data)
            try: n += int("no number")
            except ValueError as e: n += len(str(e))
            try: n += [1, 2, 3][i]
            except IndexError: n += 1
            for k, t in numbers(50):
                if k == i % 40: break
            g = numbers(5)
            next(g)
        log: list[str] = []
        try:
            with Guard(log), Guard(log): raise KeyError("k")
        except KeyError: n += 1
        if log != ["in", "in", "out", "out"] or n < 20000: print("WRONG", n)
        fs = [(lambda x, i=i: x + i) for i in range(100)]
        if sum([f(1) for f in fs]) != 5050: print("WRONG")
        rounds += 1
    print("rounds", rounds)
