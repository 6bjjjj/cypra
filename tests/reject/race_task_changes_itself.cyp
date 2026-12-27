# error: spawned code uses the global variable 'ROWS'
# two tasks change the lists in ROWS, without its name
ROWS = [[1], [2]]
def add(r: list[int]): r.append(1)
def work() -> int:
    for r in ROWS: add(r)
    return len(ROWS[0])
a = spawn work()
b = spawn work()
print(a.join(), b.join())
