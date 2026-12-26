# Tables that are tuples cannot be changed by anybody: spawned code may read them, also when it calls functions that it only knows as values, which
# could do anything as far as the compiler knows
TABLE: tuple[int, ...] = (3, 1, 4, 1, 5, 9, 2, 6)
NAMES: tuple[str, ...] = ("three", "one", "four")
PAIRS: tuple[tuple[int, str], ...] = ((1, "a"), (2, "b"))
ROWS: tuple[tuple[int, ...], ...] = ((1, 2, 3), (4, 5))
squares = tuple(i * i for i in range(10))

type Step = fn(list[int], int) -> int
def first(xs: list[int], k: int) -> int: return xs[0] + TABLE[k]
def second(xs: list[int], k: int) -> int:
    xs[0] += squares[k] + len(NAMES[k % 3])
    return xs[0] + ROWS[k % 2][1] + PAIRS[k % 2][0]
class Worker:
    step: Step
    data: list[int]
    def run(self, n: int) -> int: return sum([self.step(self.data, k) for k in range(n)])
def work(kind: int, n: int) -> int:
    w = Worker(first if kind == 0 else second, [kind, 2, 3])
    return w.run(n)
tasks = [spawn work(i % 2, i + 1) for i in range(8)]
print([t.join() for t in tasks], [work(i % 2, i + 1) for i in range(8)])
