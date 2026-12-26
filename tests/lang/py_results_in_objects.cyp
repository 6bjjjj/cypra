# What a call returns may lie inside of an object that the call has made, with or without a header, or in memory that a list of the arguments has used
# (gc.c cy_region_leave_list, cgen/regions.rs region_call). Each part had given numbers of other objects, or a crash in the next collection.

# part_of_object
# The list that a call returns lies inside of an object that the call has made
class Point_part_of_object:
    def __init__(self, k: int):
        self.k = k
        self.at_part_of_object = [k, k + 1, k + 2]

def at_part_of_object(n: int) -> list[int]:
    points = [Point_part_of_object(i * 1000003) for i in range(n)]
    s = sum(p.k for p in points)
    return points[s % n].at_part_of_object

def main_part_of_object():
    kept = [at_part_of_object(300 + k % 7) for k in range(3000)]
    print(len(kept), sum(sum(x) for x in kept))
main_part_of_object()

# part_of_object2
class Pair_part_of_object2:
    def __init__(self, k: int):
        self.a = [k] * 6
        self.b = [k + 1] * 6
def pair_part_of_object2(n: int) -> list[int]:
    cells = [Pair_part_of_object2(i) for i in range(n)]
    return cells[n // 3].b if n % 2 else cells[n // 3].a
def main_part_of_object2():
    kept = [pair_part_of_object2(300 + k % 7) for k in range(3000)]
    print(len(kept), sum(sum(x) for x in kept))
main_part_of_object2()

# bare
# The list that a call returns lies inside of an object without a header; the caller asks for its elements in the ordinary way
class Point_bare:
    def __init__(self, k: int):
        self.k = k
        self.at_bare = [k, k + 1, k + 2]
def at_bare(n: int) -> list[int]:
    points = [Point_bare(i * 1000003) for i in range(n)]
    s = sum(p.k for p in points)
    return points[s % n].at_bare
def main_bare():
    kept = [at_bare(300 + k % 7) for k in range(3000)]
    trash = [[str(i)] for i in range(300000)]
    n = 0
    for x in kept:
        if len(x) == 3: n += 1
    print(len(kept), n, len(trash))
main_bare()

# region_list
# The copy that sorted() makes is a list of main_region_list() with memory of its own, but it gets this memory inside of the region around total_region_list(...).
# The region gives it back, the next round writes into it again: by then it belongs to one of the lists in `kept`.
def total_region_list(v: list[int]) -> int:
    s = 0
    for x in v: s += x
    return s
def main_region_list():
    kept: list[list[int]] = []
    t = 0
    for k in range(2000):
        pairs = [(i, i * 7 % 100) for i in range(100)]
        t += total_region_list([p[1] for p in sorted(pairs, reverse=True)])
        kept.append([k] * 200)
    print(t, sum(1 for k in range(2000) if kept[k] != [k] * 200))
main_region_list()

# region_text
# as region_list.cyp, but the call gives a text_region_text: goose_join had no region around such a call
def text_region_text(v: list[int]) -> str:
    s = ""
    for x in v: s += str(x)
    return s
def main_region_text():
    kept: list[list[int]] = []
    t = 0
    for k in range(2000):
        pairs = [(i, i * 7 % 100) for i in range(100)]
        t += len(text_region_text([p[1] for p in sorted(pairs, reverse=True)]))
        kept.append([k] * 200)
    print(t, sum(1 for k in range(2000) if kept[k] != [k] * 200))
main_region_text()
