# error: spawned code uses the global variable 'ROWS'
# `r += [1]` changes the list itself, which lies in ROWS
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    for r in ROWS: r += [1]
    print(t.join())
main()
