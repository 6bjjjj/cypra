# the task reads one table, and the program changes the object that also knows this table, but not the table
TABLE = [[1, 1], [2, 0]]
class Player:
    def __init__(self, name: str):
        self.name = name
        self.bag: list[str] = []
        self.steps = 0
class Log:
    def __init__(self): self.lines: list[str] = []
    def write(self, s: str): self.lines.append(s)
LOG = Log()
def work(k: int) -> int: return sum(TABLE[k])
def main():
    ts = [spawn work(k) for k in range(2)]
    p = Player("a")
    for row in TABLE:
        LOG.write(str(row))
        p.steps += row[0]
        p.bag.append("x")
    try:
        if p.steps > 100: raise ValueError("too far")
    except ValueError as e: LOG.write(str(e))
    print([t.join() for t in ts], p.steps, p.bag, LOG.lines)
main()
