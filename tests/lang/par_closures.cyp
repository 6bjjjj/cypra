# A nested function whose parallel loop writes a list of the function around it: on all cores, unless something that the loop uses leads to this list
def alone(n: int) -> list[int]:
    out = [0] * n
    rows = [[1], [2]]
    def run(k: int):
        if len(rows) == 0: return
        parallel for i in range(n): out[i] = i * k
    run(3)
    return out
def by_function(n: int) -> list[int]:
    out = [i for i in range(n)]
    def back(i: int) -> int: return out[n - 1 - i]
    def run():
        parallel for i in range(n): out[i] = back(i) + 1
    run()
    return out
def by_object(n: int) -> list[int]:
    rows = [[i for i in range(n)], [5]]
    out = rows[0]
    def run():
        parallel for i in range(n): out[i] = rows[0][n - 1 - i] + 1
    run()
    return out
def by_wrapper(n: int) -> list[int]:
    out = [i for i in range(n)]
    def back(i: int) -> int: return out[n - 1 - i]
    def twice(i: int) -> int: return back(i) * 2
    def run():
        parallel for i in range(n): out[i] = twice(i)
    run()
    return out
class Box:
    def __init__(self, xs: list[int]): self.xs = xs
    def last(self, i: int) -> int: return self.xs[len(self.xs) - 1 - i]
def by_method(n: int) -> list[int]:
    out = [i for i in range(n)]
    box = Box(out)
    def run():
        parallel for i in range(n): out[i] = box.last(i) + 1
    run()
    return out
def by_lambda(n: int) -> list[int]:
    out = [i for i in range(n)]
    back = lambda i: out[n - 1 - i]
    def run():
        parallel for i in range(n): out[i] = back(i) + 3
    run()
    return out
def ordinary(n: int, f) -> list[int]:
    out = [i for i in range(n)]
    for i in range(n): out[i] = f(out, i)
    return out
N = 600
print(alone(N) == [i * 3 for i in range(N)])
print(by_function(N) == ordinary(N, lambda out, i: out[N - 1 - i] + 1), by_object(N) == by_function(N), by_method(N) == by_function(N))
print(by_wrapper(N) == ordinary(N, lambda out, i: out[N - 1 - i] * 2), by_lambda(N) == ordinary(N, lambda out, i: out[N - 1 - i] + 3))
