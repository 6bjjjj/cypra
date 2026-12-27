# error: spawned code uses the global variable 'ROW'
class Pool:
    def __init__(self): self.ts: list[Task[int]] = []
    def start(self): self.ts.append(spawn work())
    def wait(self) -> int: return sum(t.join() for t in self.ts)
def work() -> int: return sum(ROW)
ROW = [1, 2]
P = Pool()
def main():
    P.start()
    r = ROW
    r.append(1)
    print(P.wait())
main()
