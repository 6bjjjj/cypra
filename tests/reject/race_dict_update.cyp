# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    d: dict[str, list[int]] = {}
    d.update({'a': ROWS[0]})
    d['a'].append(1)
    print(t.join())
main()
