# new lists are given to functions that keep them and change them; the table that the tasks read is in none of them
TABLE = [[1], [2, 3]]
KEPT: list[list[list[int]]] = []
def keep(q: list[list[int]]) -> int:
    KEPT.append(q)
    q.append([len(q)])
    q[0].append(7)
    return len(q)
def work(k: int) -> int: return sum(len(r) for r in TABLE) + k
def main():
    ts = [spawn work(k) for k in range(2)]
    n = keep([[1]]) + keep([]) + keep([[2]] + [[3]])
    KEPT[0][0].append(n)
    print([t.join() for t in ts], n, KEPT)
main()
