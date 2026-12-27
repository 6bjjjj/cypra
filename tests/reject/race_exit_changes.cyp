# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self, r: list[int]): self.r = r
    def __enter__(self): pass
    def __exit__(self, a, b, c): self.r.append(1)
def main():
    t = spawn work()
    with Bag(ROWS[0]): pass
    print(t.join())
main()
