# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[int]): self.r = r
    def add(self, k: int): self.r.append(k)
def main():
    t = spawn work()
    f = Bag(ROWS[0]).add
    f(3)
    print(t.join())
main()
