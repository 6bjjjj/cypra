# error: spawned code uses the global variable 'A'
# the constructor of the base class keeps the list
class Base:
    def __init__(self, r: list[int]): self.r = r
class Child(Base):
    def __init__(self, r: list[int]):
        super().__init__(r)
        self.n = 0
    def add(self): self.r.append(1)
A = [1, 2]
def work() -> int: return sum(A)
def main():
    c = Child(A)
    t = spawn work()
    c.add()
    print(t.join())
main()
