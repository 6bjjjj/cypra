# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Bag:
    def __init__(self): self.r = [0]
def main():
    t = spawn work()
    b = Bag()
    setattr(b, 'r', ROWS[0])
    b.r.append(1)
    print(t.join())
main()
