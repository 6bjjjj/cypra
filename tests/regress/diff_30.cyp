# expected (Python): 11 11   -- actual: "'super' is not defined": super().name works only as a call, not for a property or field
class A:
    @property
    def p(self) -> int: return 1
class B(A):
    @property
    def p(self) -> int: return super().p + 10
    def q(self) -> int: return super().p + 10
print(B().p, B().q())
