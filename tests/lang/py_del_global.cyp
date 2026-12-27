# `del` of a variable of the module inside of functions: everybody who reads it afterwards notices
g = 5
h = [1, 2]
t = "text"
k = 1


def drop() -> int:
    global g
    try:
        del g
        return 1
    except NameError:
        return 0


def show() -> str:
    try:
        return f"g is {g}"
    except NameError:
        return "no g"


def drop_list() -> None:
    global h
    del h


def look() -> int:
    try:
        return len(h)
    except NameError:
        return -1


def give(n: int) -> None:
    global g, h, t
    g = n
    h = [n] * n
    t = f"text {n}"


def drop_text(how: bool) -> str:
    global t
    if how:
        del t
    try:
        return t
    except NameError:
        return "gone"


def drop_and_set() -> int:
    global k
    del k
    k = 7
    return k + k


def in_loop() -> list[int]:
    global g
    out: list[int] = []
    for i in range(4):
        g = i
        out.append(g)
        del g
        try:
            out.append(g)
        except NameError:
            out.append(-1)
    return out


print(show(), look())
print([drop() for _ in range(3)], show())
drop_list()
print(look())
give(3)
print(show(), look(), drop(), show(), drop(), show())
print(drop_text(False), drop_text(True), drop_text(False))
give(4)
print(drop_text(False), show(), look())
print(drop_and_set(), k, in_loop(), show())
give(2)
print(g, h, t)
drop()
try:
    print(g)
except NameError:
    print("the module sees it, too")
