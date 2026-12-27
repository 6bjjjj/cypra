# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def key(r: list[int]) -> int:
    r.append(1)
    return len(r)
def main():
    t = spawn work()
    print(len(list(filter(lambda r: key(r) > 1, ROWS))))
    print(t.join())
main()
