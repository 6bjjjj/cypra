# expected: prints same, 2
# happens:  "error: 'E.A' is not a class or variant ... while checking compare(?, E) for this call": the template is checked while the
#           element type of groups is still unknown (it is settled by the append below) and the error of that first try is final
enum E:
    A(n: int)
    B
def compare(a, b):
    match a:
        case E.A(x): return x
        case _: return 0
def grouped(xs):
    groups = []
    for x in xs:
        if groups and compare(groups[-1], x) == 1: print("same")
        groups.append(x)
    return len(groups)
print(grouped([E.A(1), E.B]))
