ROWS = [[1, 2], [3]]
def work(k: int) -> int: return len(ROWS[k])
def main():
    ts = [spawn work(k) for k in range(2)]
    flat = sum(ROWS, [])
    flat.append(4)
    print([t.join() for t in ts], flat)
main()
