# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    match ROWS[0]:
        case [a, *rest] as r: r.append(a)
        case _: pass
    print(t.join())
main()
