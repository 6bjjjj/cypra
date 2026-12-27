# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Stack[T]:
    def __init__(self): self.xs: list[T] = []
    def push(self, x: T): self.xs.append(x)
    def pop(self) -> T: return self.xs.pop()
def main():
    t = spawn work()
    s = Stack[list[int]]()
    s.push(ROWS[0])
    s.pop().append(1)
    print(t.join())
main()
