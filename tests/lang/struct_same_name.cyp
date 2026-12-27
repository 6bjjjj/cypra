# the names of methods say nothing about what they change: add() of a list wrapper class and add() of a struct
struct Sum:
    n: int = 0
    def add(self, k: int): self.n += k
class Out:
    def __init__(self): self.lines: list[int] = []
    def add(self, k: int): self.lines.append(k)
struct Report:
    out: Out
    def target(self) -> Out: return self.out
    def show(self, k: int): self.target().add(k)
def report(o: Out) -> Report:
    r = Report(o)
    r.show(0)
    return r
def main():
    o = Out()
    s = Sum()
    s.add(3)
    report(o).show(s.n)
    print(o.lines, s.n)
main()
