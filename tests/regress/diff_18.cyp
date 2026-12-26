# A field that is read before it is set: AttributeError.
class A:
    def __init__(self):
        self.x = 1
        self.show()
    def show(self): print("A")
class B(A):
    def __init__(self):
        super().__init__()
        self.s = "abc"
        self.xs = [1, 2]
    def show(self):
        print("B")
        print(len(self.xs), self.s, len(self.s))
B()
