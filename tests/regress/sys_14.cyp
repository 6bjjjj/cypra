# expected: 3 (a test for one variant; the alternative is a match with 'case _')
# happens:  error: unknown type 'E.A'      no hint
enum E:
    A(n: int)
    B
e = E.A(3)
if isinstance(e, E.A): print(e.n)
