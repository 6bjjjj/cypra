"""len(), [], [:] and zip(*...) of a number: the exception comes when the line runs, not before. A function may count on it, or never be called so"""


def size(m: list) -> int:
    return len(m[0])


def item(m: list) -> int:
    return m[0][0]


def part(m: list) -> list:
    return m[0][0:1]


def columns(m: list) -> list:
    return [sum(t) for t in zip(*m)]


print(size([[5, 6]]), item([[5, 6]]), part([[5, 6]]), columns([[1, 2], [3, 4]]), columns([]))
for text, f in (("size", size), ("item", item)):
    try:
        print(f([3]))
    except TypeError as e:
        print(text, "TypeError:", e)
try:
    print(part([2.5]))
except TypeError as e:
    print("TypeError:", e)
try:
    print(columns([3, 4]))
except TypeError as e:
    print("TypeError:", e)


def is_matrix(m: object) -> bool:
    if not isinstance(m, int) and not isinstance(m[0], int):
        return True
    raise TypeError("Expected a matrix, got int/list instead")


def add(*matrices: list[list[int]]) -> list[list[int]]:
    if all(is_matrix(m) for m in matrices):
        for m in matrices[1:]:
            if (len(m), len(m[0])) != (len(matrices[0]), len(matrices[0][0])):
                raise ValueError("other sizes")
        return [[sum(t) for t in zip(*m)] for m in zip(*matrices)]
    raise TypeError("Expected a matrix, got int/list instead")


print(add([[1, 2], [3, 4]], [[2, 3], [4, 5]]))
try:
    print(add([3], [4, 5]))
except TypeError as e:
    print("TypeError:", e)
