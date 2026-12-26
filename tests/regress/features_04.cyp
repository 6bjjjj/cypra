# EXPECTED: [3, 3, 3, 3, 7] 404, then IndexError
# ACTUAL:   [0, 0, 0, 0, 7] 404, then no error: __repr__/__eq__ hidden in f-string, == and 'in' run user code that the optimiser takes for pure
class K:
    xs: list[int]
    def __repr__(self) -> str:
        for i in range(100): self.xs.append(7)
        return "k"
    def __eq__(self, o: K) -> bool:
        self.xs.clear()
        return False
def f(xs: list[int], k: list[K]):
    for i in range(len(xs)):
        xs[i] = len(f"{k}")
def g(xs: list[int], k: list[K], o: K):
    for i in range(len(xs)):
        xs[i] = 1 if o in k else 2
def main():
    xs = [0] * 4
    f(xs, [K(xs)])
    print(xs[:5], len(xs), "expected [3, 3, 3, 3, 7] 404")
    xs = [0] * 4
    try:
        g(xs, [K(xs)], K(xs))
        print("no error", xs, "expected IndexError")
    except IndexError as e: print("ok", e)
main()
