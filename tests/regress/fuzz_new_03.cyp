# UNSOUND: data race accepted. The summary of a function that is computed under an unfinished caller is kept when the
# call cycle goes through str()/f-string/print (an implicit __str__ call): Fx::recursive -> callees() does not list
# implicit dunder calls (effects.rs, 'callees'). The first loop is harmless and must stay; without it the second one is rejected.
# expected: compile error "data race" for the second loop
# happens:  accepted; prints about 40000 instead of 200000
class P:
    n: int = 0
class A:
    p: P
    k: int
    def __str__(self) -> str:
        s = str(B(self.p, self.k - 1)) if self.k > 0 else "a"
        self.p.n += 1
        return s
class B:
    p: P
    k: int
    def __str__(self) -> str:
        return str(A(self.p, self.k - 1)) if self.k > 0 else "b"
def go1():
    parallel for i in range(1000):
        s = str(A(P(), 3))
def go2(shared: P):
    parallel for i in range(100000):
        s = str(B(shared, 3))
go1()
p = P()
go2(p)
print(p.n)
