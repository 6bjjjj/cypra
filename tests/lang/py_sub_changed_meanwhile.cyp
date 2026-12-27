# isinstance(self.pet, Dog) says what is there now. When a method, a yield or a nested function puts another object there, the program goes on with that one, as far as it has what the program asks for.
from typing import Iterator, Optional

class Pet:
    def __init__(self, name: str) -> None: self.name = name
    def info(self) -> str: return "pet " + self.name
class Dog(Pet):
    def __init__(self, name: str) -> None:
        super().__init__(name)
        self.tricks = ["sit", "roll"]
        self.age = 3
    def bark(self) -> str: return self.name + " barks"
class Fish(Pet):
    def info(self) -> str: return "fish " + self.name
class Home:
    def __init__(self) -> None: self.pet: Pet = Dog("rex")
    def swap(self) -> None: self.pet = Fish("nemo") if isinstance(self.pet, Dog) else Dog("rex")
    def look(self) -> str:
        if isinstance(self.pet, Dog):
            out = self.pet.bark()
            self.swap()
            return f"{out} {self.pet.name} {self.pet.info()} {self.pet.tricks}"
        return "no dog"
    def common(self) -> str:
        if isinstance(self.pet, Dog):
            self.swap()
            return f"{self.pet.name} {self.pet.info()}"
        return "no dog"
    def steps(self) -> Iterator[str]:
        if isinstance(self.pet, Dog):
            yield self.pet.bark()
            yield self.pet.info()
            yield str(self.pet.age)
h = Home()
try: print(h.look())
except AttributeError as e: print("AttributeError", e)
print(h.look(), h.pet.info())
h = Home()
print(h.common(), "|", h.common())
h = Home()
try:
    for s in h.steps():
        print(s)
        h.swap()
        h.swap()
        if s.startswith("pet"): h.swap()
except AttributeError as e: print("AttributeError", e)
def local() -> str:
    p: Pet = Dog("a")
    def change() -> None:
        nonlocal p
        p = Fish("b")
    if isinstance(p, Dog):
        change()
        out = p.info()
        try: return out + p.bark()
        except AttributeError as e: return f"{out} AttributeError {e}"
    return "?"
print(local())

class State:
    name = "state"
    def __init__(self, n: int) -> None: self.n = n
    def info(self) -> str: return f"{self.name}{self.n}"
class Idle(State):
    name = "idle"
    def start(self) -> str: return "starting"
class Run(State):
    name = "run"
    def info(self) -> str: return "running " + super().info()
class Machine:
    def __init__(self) -> None:
        self.state: State = Idle(1)
        self.last: Optional[State] = None
    def go(self) -> None:
        self.last = self.state
        self.state = Run(2) if isinstance(self.state, Idle) else Idle(3)
    def step(self) -> str:
        if isinstance(self.state, Idle):
            text = self.state.start()
            self.go()
            return f"{text} -> {self.state.info()} {self.state.n} {self.state.name}"
        self.go()
        return self.state.info()
m = Machine()
print(m.step(), "|", m.step(), "|", m.step())

# the same without types, and with methods and properties that the first class has versions of, too
class Mode:
    name = "mode"
    def __init__(self, n): self.n = n
    def info(self): return f"{self.name}{self.n}"
    def add(self, k): return self.n + k
    @property
    def title(self): return self.name.upper()
class Rest(Mode):
    name = "rest"
    def info(self): return "rest info"
    def start(self): return "starting"
class Work(Mode):
    name = "work"
    def info(self): return "working " + super().info()
    @property
    def title(self): return "WORKING"
class Robot:
    def __init__(self):
        self.mode = Rest(1)
        self.count = 0
    def go(self):
        self.count += 1
        self.mode = Work(2) if isinstance(self.mode, Rest) else Rest(3)
    def step(self):
        if isinstance(self.mode, Rest):
            text = self.mode.start()
            self.go()
            return f"{text} -> {self.mode.info()} {self.mode.n} {self.mode.title} {self.mode.add(1)}"
        self.go()
        return self.mode.info()
r = Robot()
print(r.step(), "|", r.step(), "|", r.step(), r.count)
class Voice:
    def say(self, loud: bool = False) -> str: return "voice"
class Woof(Voice):
    def say(self, loud: bool = False) -> str: return "WOOF" if loud else "woof"
    def wag(self) -> str: return "wag "
class Blub(Voice):
    def say(self, loud: bool = False) -> str: return "BLUB" if loud else "blub"
class Box:
    def __init__(self) -> None: self.voice: Voice = Woof()
    def swap(self) -> None: self.voice = Blub()
    def listen(self) -> str:
        if isinstance(self.voice, Woof):
            a = self.voice.wag() + self.voice.say(True)
            self.swap()
            return f"{a} {self.voice.say(True)} {self.voice.say()}"
        return "none"
print(Box().listen())
