# EXPECTED: 2 3 2 2 2
# ACTUAL:   field 1, narrowed field 1, global 1: a struct method on an optional field or global works on a copy and the change is lost
struct P:
    x: int
    def inc(self): self.x += 1
class C:
    p: P? = None
g: P? = P(1)
def main():
    c = C(P(1))
    c.p!.inc()
    print("field", c.p!.x)
    if c.p is not None: c.p.inc()
    print("narrowed field", c.p!.x)
    l: P? = P(1)
    l!.inc()
    print("local", l!.x)
def q(o: P?):
    o!.inc()
    print("param", o!.x)
main()
q(P(1))
g!.inc()
print("global", g!.x)
