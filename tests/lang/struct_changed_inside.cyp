# A property, an index or a method hands out a struct, and one of its methods changes it through its parts: the struct that is stored changes, not a copy
struct S:
    name: str = ""
    def put(self, t: str): self.name = t
struct W:
    s: S = S()
    def deep(self, t: str): self.s.put(t)
    def flat(self, t: str): self.s.name = t
class Box:
    w: list[W] = [W()]
    def __setitem__(self, i: int, t: str): pass
    def __getitem__(self, i: int): return self.w[i]
    def at(self, i: int): return self.w[i]
    @property
    def one(self): return self.w[0]
def main():
    d = Box()
    d[0].deep("a")
    print(d.w[0].s.name)
    d[0].flat("b")
    print(d.w[0].s.name)
    d[0].s.put("c")
    print(d.w[0].s.name)
    d.at(0).deep("d")
    print(d.w[0].s.name)
    d.one.deep("e")
    print(d.w[0].s.name)
    d.w[0].deep("f")
    print(d.w[0].s.name)
main()
