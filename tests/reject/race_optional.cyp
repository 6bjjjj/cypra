# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def find(ok: bool) -> list[int]?: return ROWS[0] if ok else None
def main():
    t = spawn work()
    r = find(True)
    if r is not None: r.append(1)
    print(t.join())
main()
