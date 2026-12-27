# error: spawned code uses the global variable 'ROWS'
# a function value gets a list of ROWS while the task is running, and changes it
ROWS = [[1], [2]]
def add(r: list[int]): r.append(1)
def each(rows: list[list[int]], f: fn(list[int])):
    for r in rows: f(r)
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    each(ROWS, add)
    print(t.join())
main()
