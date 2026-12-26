# EXPECTED: compile error
# ACTUAL:   compiles; wrong number: objs[i].n for a list of class instances, the elements can be one object
class C:
    n: int
def main():
    objs = [C(1)] * 3000000
    parallel for i in range(3000000):
        objs[i].n = (objs[i].n * 3 + 1) % 1000003
    s = C(1)
    for i in range(3000000): s.n = (s.n * 3 + 1) % 1000003
    print(objs[0].n, "sequential answer", s.n)
main()
