class Animal:
    def __init__(self, name):
        self.name = name
    def speak(self):
        pass
    def legs(self, n=4):
        return n
    def weight(self):
        return 0
    def nick(self):
        return None

class Dog(Animal):
    def speak(self):
        return f"{self.name} says woof"
    def weight(self):
        return 12.5
    def nick(self):
        return "rex"

class Bird(Animal):
    def speak(self):
        return "tweet"
    def legs(self, n=2):
        return n
    def weight(self, extra=1):
        return 0.25 * extra

xs = [Dog("Rex"), Bird("Tweety")]
for a in xs:
    print(a.speak(), a.legs(), a.legs(7), a.nick(), f"{a.weight():.2f}")
    print(a.speak().upper())

class Base:
    def run(self, x, times=1):
        return x * times
class Sub(Base):
    def run(self, x, times=3, sep="-"):
        return x + times
for b in [Base(), Sub()]:
    print(b.run(5), b.run(5, 2), b.run(times=4, x=1))

class Q:
    def go(self):
        pass
class R(Q):
    def go(self):
        return "r"
for q in [Q(), R()]:
    print(q.go())
