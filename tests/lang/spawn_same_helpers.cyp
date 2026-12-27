# the same helpers and the same names of variables are used for a table that a task reads and for lists that change
class Node:
    def __init__(self, name: str, kids: list[int]):
        self.name = name
        self.kids = kids
def grid(w: int, h: int) -> list[list[int]]:
    out: list[list[int]] = []
    for _ in range(h): out.append([0] * w)
    return out
def first(rows: list[list[int]]) -> list[int]: return rows[0]
def add(rows: list[list[int]], k: int):
    for r in rows: r.append(k)
def keep(names: dict[str, Node], n: Node): names[n.name] = n
TABLE = grid(3, 2)
NODES: dict[str, Node] = {}
OTHERS: dict[str, Node] = {}
KIDS = [1, 2, 3]
for row in TABLE: print(row)
def work(k: int) -> int:
    n = k
    for row in TABLE: n += len(row)
    return n + len(first(TABLE)) + sum(KIDS) + len(grid(2, 2))
def main():
    ts = [spawn work(k) for k in range(3)]
    board = grid(4, 4)
    for name, m in [("table", TABLE), ("board", board)]: print(name, len(m))
    add(board, 7)
    first(board).append(8)
    for row in board: row.append(9)
    keep(OTHERS, Node("a", [1]))
    for name, node in OTHERS.items(): node.kids.append(2)
    copy = sorted(TABLE)
    copy.append([5])
    both = [TABLE[0], board[0]]
    both.pop()
    print([t.join() for t in ts], len(board[0]), len(OTHERS["a"].kids), len(copy), len(both))
main()
