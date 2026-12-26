# UNSOUND: a variable assigned with ':=' in the arguments of 'obj?.method(...)' counts as assigned even if obj is None.
# expected: error: 'x' may be used before it is assigned (as for '??')
# actual:   check passes, "fatal: internal error (access violation)", exit code 3
class A:
    def m(self, s: str) -> int: return 1
def f(n: A?):
    y = n?.m(x := "abc")
    print(x + "!")
f(None)
