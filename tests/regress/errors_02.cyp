# A virtual method called from the parent's __init__ reads a field that the child has not set yet: AttributeError, as in Python.
class A:
    def __init__(self):
        self.go()
    def go(self): pass
class B(A):
    s: str
    def __init__(self):
        super().__init__()
        self.s = "a"
    def go(self): print(self.s + "!")
B()
