# := in a generator sets the variable of the function around it, when the generator runs.
def last_of(xs: list[int]) -> int:
    g = (last := x for x in xs)
    for v in g: pass
    return last
print(last_of([3, 4, 5]))
try: print(last_of([]))
except NameError as e: print(type(e).__name__, e)
def first_big(xs: list[int], top: int) -> str:
    if any((hit := x) > top for x in xs): return f"found {hit}"
    try: return f"nothing, the last was {hit}"
    except UnboundLocalError as e: return str(e)
print(first_big([1, 5, 9], 4), first_big([1, 2], 4), first_big([], 4))
print(all((m := q) < 3 for q in [1, 2, 7, 1]), m)
def names(xs: list[str]) -> str:
    size = sum(len(w := x) for x in xs)
    return f"{size} {w}"
print(names(["a", "bcd"]))
