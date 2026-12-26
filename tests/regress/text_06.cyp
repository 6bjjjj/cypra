# expected: prints same, 2 (Python runs this file and prints that)
# happens:  the generated C is rejected: "too many arguments to function 'fn4'; expected 0, have 1"
#           rank() was specialised for the still unknown element type of groups and that instance stays
class A:
    def rank(self): return 1
def rank(v):
    k = v.rank()
    if k == 1: return 2
    return k
def compare(a, b):
    ra, rb = rank(a), rank(b)
    return ra - rb
def grouped(xs):
    groups = []
    for x in xs:
        if groups and compare(groups[-1], x) == 0: print("same")
        groups.append(x)
    return len(groups)
print(grouped([A(), A()]))
