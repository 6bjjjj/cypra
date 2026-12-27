# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[list[int]]): self.r = r
    def __setitem__(self, k: int, v: int): self.r[k].append(v)
def main():
    t = spawn work()
    b = Bag(ROWS)
    b[0] = 7
    print(t.join())
main()
