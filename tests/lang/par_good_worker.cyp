class Shape:
    q: list[int]
class Worker:
    def __init__(self, s: Shape):
        self.s = s
        self.first = [0.0] * 4
    def go(self, w: list[float]):
        for c in range(4): self.first[c] = w[c]
def work(s: Shape, w: list[float], k: int) -> float:
    me = Worker(s)
    me.go(w)
    return me.first[k]
s = Shape([1])
w = [1.0, 2.0, 3.0, 4.0]
print(parallel [work(s, w, k) for k in range(4)])
