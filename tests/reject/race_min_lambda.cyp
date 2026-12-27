# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def key(r: list[int]) -> int:
    r.append(1)
    return len(r)
def main():
    t = spawn work()
    print(min(ROWS, key=lambda r: key(r)))
    print(t.join())
main()
