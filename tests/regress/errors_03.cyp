# A global of type int/float/bool that was never assigned: NameError, not 0.
def show() -> int: return total
if len("a") == 2:
    total = 5
print(show())
class A:
    n: int
    def __init__(self):
        self.dump()
        self.n = 1
    def dump(self): print(self.n)
A()   # prints 0 as well
