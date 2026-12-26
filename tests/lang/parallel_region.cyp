# A call that computes with several threads and returns a number gives its memory back at once, and nothing else goes with it
type Matrix = list[list[float]]

def part(a: Matrix, lo: int, hi: int) -> Matrix: return [[x * 2.0 for x in a[i]] for i in range(lo, hi)]
def doubled(a: Matrix, parts: int) -> Matrix:
    n = len(a)
    return [row for p in parallel [part(a, n * k // parts, n * (k + 1) // parts) for k in range(parts)] for row in p]
def middle(a: Matrix, parts: int) -> float:
    c = doubled(a, parts)
    return c[len(c) // 2][3]

class Keeper:
    last: Matrix = []
    names: list[str] = []
    total: float = 0.0
    def step(self, a: Matrix, k: int) -> float:
        b = doubled(a, 1 + k % 5)
        if k % 7 == 0: self.last = b
        self.total += b[k % len(b)][1]
        return b[0][2]
    def text(self, k: int) -> int:
        v = parallel [f"<{i * k}>" for i in range(20)]
        if k % 10 == 3: self.names.append(v[k % 20])
        return len(v[3])
    def fails(self, k: int) -> int:
        w = parallel [100 // (i - k) for i in range(8)]
        return w[0]

def main():
    a = [[float(i * j) for j in range(50)] for i in range(200)]
    s, keep, n = 0.0, Keeper(), 0
    for k in range(300):
        s += middle(a, 1 + k % 4)
        s += keep.step(a, k)
        n += keep.text(k)
        try: n += keep.fails(k)
        except ZeroDivisionError: n += 1000
    print(s, keep.total, n, keep.names)
    print(len(keep.last), sum(sum(row) for row in keep.last))
main()
