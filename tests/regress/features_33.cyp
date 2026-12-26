# EXPECTED: C(p=P(x=5))
# ACTUAL:   error: this value may be None. Also 'if o is not None: o.x = 5' for o: P?
struct P:
    x: int
class C:
    p: P? = None
def main():
    c = C(P(1))
    c.p!.x = 5
    print(c)
main()
