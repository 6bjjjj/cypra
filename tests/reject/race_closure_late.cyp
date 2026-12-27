# error: spawned code uses the global variable 'ROWS'
# the closure is made before the task starts, and changes ROWS when it is called
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def maker(rows: list[list[int]]) -> fn() -> int:
    def f() -> int:
        rows[0].append(1)
        return 0
    return f
def main():
    f = maker(ROWS)
    t = spawn work()
    f()
    print(t.join())
main()
