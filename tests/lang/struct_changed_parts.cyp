# The same through fields of every kind, setattr, and methods that call one another
struct S:
    n: int = 0
    def put(self, v: int): self.n = v
struct W:
    s: S = S()
    t: (S, int) = (S(), 0)
    o: S? = S()
    n: int = 0
    def field_method(self, v: int): self.s.put(v)
    def tuple_field(self, v: int): self.t[0].n = v
    def tuple_method(self, v: int): self.t[0].put(v)
    def opt_field(self, v: int): self.o!.n = v
    def opt_method(self, v: int): self.o!.put(v)
    def setattr_(self, v: int): setattr(self, "n", v)
    def deep1(self, v: int): self.deep2(v)
    def deep2(self, v: int): self.deep3(v)
    def deep3(self, v: int): self.deep4(v)
    def deep4(self, v: int): self.deep5(v)
    def deep5(self, v: int): self.n = v
    def star(self, v: int): _, *self.xs, self.n = 1, 2, v
    xs: list[int] = []
class Box:
    w: list[W] = [W()]
    def __getitem__(self, i: int): return self.w[i]
def main():
    d = Box()
    d[0].field_method(1); print("self.s.put(v)", d.w[0].s.n)
    d[0].tuple_field(2); print("self.t[0].n = v", d.w[0].t[0].n)
    d[0].tuple_method(3); print("self.t[0].put(v)", d.w[0].t[0].n)
    d[0].opt_field(4); print("self.o!.n = v", d.w[0].o!.n)
    d[0].opt_method(5); print("self.o!.put(v)", d.w[0].o!.n)
    d[0].setattr_(6); print("setattr(self, 'n', v)", d.w[0].n)
    d[0].deep1(7); print("five calls deep", d.w[0].n)
    d[0].star(9); print("star", d.w[0].n)
main()
