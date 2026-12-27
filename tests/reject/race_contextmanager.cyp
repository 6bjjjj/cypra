# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[int]): self.r = r
    def __enter__(self) -> list[int]: return self.r
    def __exit__(self, a, b, c): pass
def main():
    t = spawn work()
    with Bag(ROWS[0]) as r: r.append(1)
    print(t.join())
main()
