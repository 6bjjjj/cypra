# error: spawned code uses the global variable 'INDEX'
# the helper puts a new list into INDEX, by its parameter, and changes the list afterwards
INDEX: dict[str, list[int]] = {}
def fill(d: dict[str, list[int]]) -> int:
    r = [1]
    d["a"] = r
    t = spawn work()
    r.append(2)
    return t.join()
def work() -> int: return len(INDEX["a"])
print(fill(INDEX))
