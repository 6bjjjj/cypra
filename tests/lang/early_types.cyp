# isinstance is decided while compiling. Here the function is seen before the list, dictionary or variable has its first value:
# the answer has to be the one for the type that it gets further down.
def kind(p):
    if isinstance(p, int): return "int"
    if isinstance(p, str): return "str"
    if isinstance(p, (list, tuple)): return "many"
    return "?"


def total(p):
    if isinstance(p, list): return sum([total(x) for x in p])
    return p


def render(p) -> str:
    if isinstance(p, (list, tuple)): return "".join([render(x) for x in p])
    elif isinstance(p, int): return str(p)
    else: return "?"


def box(*parts): return "<" + render(parts) + ">"


class Animal: pass
class Dog(Animal): pass


def animal(x):
    if isinstance(x, Dog): return "dog"
    if isinstance(x, Animal): return "animal"
    return "?"


class Store:
    def __init__(self):
        self.items = []
        self.last = None

    def put(self, x):
        self.items.append(x)
        self.last = x

    def show(self): return [kind(x) for x in self.items], isinstance(self.last, list)


# the first element comes after the question
xs, d, animals, one = [], {}, [], None
for i in range(3):
    print([kind(x) for x in xs], [kind(k) + kind(v) for k, v in d.items()], [animal(a) for a in animals], kind(one) if one is not None else "none")
    xs.append(3)
    d[str(i)] = [i]
    animals.append(Dog())
    one = "text"

s = Store()
print(s.show())
s.put([1])
print(s.show())

# nothing ever comes: the answer for a type without values must not be used for real ones
print([kind(x) for x in ()], [kind(x) for x in []], kind(3), kind("a"))
print(render(()), render((3,)), render([]), render([3, [4, []]]), box("n", 3), box([]), box(()))
print(total([]), total([4]), total([[1, 2], [3]]))

# a list that may be None
maybe = None
for i in range(3):
    if isinstance(maybe, list):
        print("list", len(maybe))
    else:
        print("no list", maybe)
    maybe = [i] if i else None
r = {"x": [1, 2]}.get("x")
print(isinstance(r, list), isinstance(r, (list, tuple)), isinstance(r, dict), isinstance(r, (int, list)), isinstance({"x": [1]}.get("y"), list))
