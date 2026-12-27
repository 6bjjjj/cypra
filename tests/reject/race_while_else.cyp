# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    k = 0
    r = [0]
    while k < 2:
        r.append(k)
        r = ROWS[k]
        k += 1
    print(t.join())
main()
