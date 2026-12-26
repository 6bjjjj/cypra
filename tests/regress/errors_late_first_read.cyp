# MISSING: a method that reads an attribute is checked before any code that stores it, so the attribute has no type yet; the error
# names the attribute (it said "'describe' never returns: its recursion has no end").
# expected (Python): AttributeError: 'Grown' object has no attribute 'size', then 1000
class Sized:
    def describe(self):
        return self.size
class Grown(Sized):
    def grow(self):
        self.size = 1000
g = Grown()
try:
    print(g.describe())
except AttributeError as e:
    print("AttributeError:", e)
g.grow()
print(g.describe())
