# BAD MESSAGE: super(B, self), the Python 2 form that is still valid in Python 3.
# expected: hint: write super().f()
# actual:   error: 'super' is not defined
class A:
    def f(self): return 1
class B(A):
    def f(self): return super(B, self).f()
print(B().f())
