# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[int]): self.r = r
    def __iadd__(self, k: int):
        self.r.append(k)
        return self
def main():
    t = spawn work()
    b = Bag(ROWS[0])
    b += 3
    print(t.join())
main()
