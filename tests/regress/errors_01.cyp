# UNSOUND: an early 'return' in __init__ skips the check that every field is set.
# expected: error: __init__ does not set field 'x' on every path (as it already does for if/try/for/match)
# actual:   'cypra check' says ok; the program dies with "fatal: internal error (access violation)", exit code 3
class A:
    x: str
    def __init__(self, n: int):
        if n == 0: return
        self.x = "a"
print(A(0).x + "b")
