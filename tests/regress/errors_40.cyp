# A class method gets the class as its first argument.
class A:
    @classmethod
    def make(cls): return cls()
print(A.make())
