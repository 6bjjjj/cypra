# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def same[T](x: T) -> T: return x
def main():
    t = spawn work()
    same(ROWS[0]).append(1)
    print(t.join())
main()
