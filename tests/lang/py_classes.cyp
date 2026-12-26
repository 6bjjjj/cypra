class Animal:
    def __init__(self, name: str):
        self.name = name
        self.tags = []
    def speak(self):
        return "..."
    def intro(self):
        return self.name + " says " + self.speak()
class Dog(Animal):
    def speak(self):
        return "woof"
class Puppy(Dog):
    def __init__(self, name: str, age: int):
        super().__init__(name)
        self.age = age
    def speak(self):
        return super().speak() + "!"
animals = [Animal("x"), Dog("Rex"), Puppy("Bit", 1)]
for a in animals:
    print(a.intro())
a = animals[2]
a.tags.append("small")
print(a.tags, isinstance(a, Dog), isinstance(animals[0], Dog))

class Vec:
    def __init__(self, x: float, y: float):
        self.x = x
        self.y = y
    def __add__(self, o):
        return Vec(self.x + o.x, self.y + o.y)
    def __mul__(self, k):
        return Vec(self.x * k, self.y * k)
    def __eq__(self, o: "Vec") -> bool:
        return self.x == o.x and self.y == o.y
    def __repr__(self) -> str:
        return f"Vec({self.x}, {self.y})"
    def __lt__(self, o: "Vec") -> bool:
        return self.x < o.x
v = Vec(1.0, 2.0) + Vec(3.0, 4.0) * 2
print(v, v == Vec(7.0, 10.0), v != Vec(7.0, 10.0), [v], sorted([Vec(2.0, 0.0), Vec(1.0, 0.0)]))

class Stack:
    def __init__(self):
        self.items = []
    def push(self, x: int):
        self.items.append(x)
    def pop(self):
        return self.items.pop()
    def __len__(self):
        return len(self.items)
    def __iter__(self):
        for x in self.items:
            yield x
    def __contains__(self, x: int):
        return x in self.items
    def __getitem__(self, i: int):
        return self.items[i]
s = Stack()
for i in range(5):
    s.push(i * i)
print(len(s), s.pop(), s.pop(), 4 in s, 5 in s, s[1], [x for x in s])

def counter():
    n = 0
    def inc():
        nonlocal n
        n += 1
        return n
    return inc
c = counter()
c(); c()
print(c())
def gen(n):
    a, b = 0, 1
    while a < n:
        yield a
        a, b = b, a + b
print(list(gen(50)), sum(gen(100)))
g = gen(5)
print(next(g), next(g), next(g))
def apply(f, x):
    return f(x)
print(apply(lambda x: x * 2, 21), apply(str, 5) + "!")
class Temp:
    @staticmethod
    def f2c(f):
        return (f - 32) * 5 / 9
    @property
    def two(self):
        return 2
print(Temp.f2c(212), Temp().two)
