"""A result whose type depends on a flag: `f(xs, lazy=True)`. In a .py file the annotation `bool` is a comment, each constant has its own version of the function"""


def transpose(m: list[list[int]], return_map: bool = True) -> list[list[int]] | map:
    if return_map:
        return map(list, zip(*m))
    else:
        return list(map(list, zip(*m)))


print(transpose([[1, 2], [3, 4]], return_map=False))
print(list(transpose([[1, 2], [3, 4]])))
print([sum(r) for r in transpose([[1, 2], [3, 4]], True)])


def never_called(n: int, text: bool = False) -> int | str:
    if text:
        return str(n)
    return n


def number(n: int, text: bool = False) -> int | str:
    if text:
        return str(n)
    return n


print(number(4) + 1, number(4, True) + "1", number(4, text=True) + "2")


class Box:
    def __init__(self, items: list[int]):
        self.items = items

    def get(self, k: int, *, as_list: bool = False) -> int | list[int]:
        if not as_list:
            return self.items[k]
        return [self.items[k]]


b = Box([5, 6, 7])
print(b.get(1) + 1, b.get(1, as_list=True) + [1])


def deep(n: int, names: bool = False) -> list[int] | list[str]:
    if names:
        return [str(n)] if n == 0 else deep(n - 1, names=True) + [str(n)]
    return [n] if n == 0 else deep(n - 1) + [n]


print(deep(3), deep(2, names=True))
