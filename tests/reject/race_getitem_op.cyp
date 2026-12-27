# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[list[int]]): self.r = r
    def __getitem__(self, k: int) -> list[int]: return self.r[k]
def main():
    t = spawn work()
    b = Bag(ROWS)
    b[0].append(1)
    print(t.join())
main()
