class P:
    def __init__(self, name, age=0, tag=None):
        self.name = name
        self.age = age
        self.tag = tag
        self.log = []
    def older(self, n): return P(self.name, self.age + n, self.tag)
    def note(self, x): self.log.append(x)
    def __repr__(self): return f"P({self.name}, {self.age}, {self.tag}, {self.log})"
p = P("ali", 5)
p.note("hi")
print(p, p.older(3), P("sara", tag="x"))
class Node:
    def __init__(self, value, next=None):
        self.value = value
        self.next = next
n = Node(1, Node(2, Node(3)))
s = 0
while n is not None:
    s += n.value
    n = n.next
print(s)
class Shape:
    def __init__(self, w, h): self.w, self.h = w, h
    def area(self): return self.w * self.h
class Sq(Shape):
    def __init__(self, a): super().__init__(a, a)
print(Sq(3.0).area())
def walk(k, label=None):
    if label is not None: print(label)
    if k == 0: return
    walk(k - 1, label)
walk(3)
walk(1, "z")
