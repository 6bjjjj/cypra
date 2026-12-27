class BadRow(Exception):
    def __init__(self, row: list[int]):
        super().__init__("bad row")
        self.row = row
TABLE = [[3, 2], [1, 4]]
LOG: list[list[int]] = [[1, 2], [5, 6]]
def check(r: list[int]) -> int:
    if r[0] > 100: raise BadRow(r)
    return r[0]
def work(k: int) -> int: return sum(check(r) for r in TABLE) + k
def main():
    t = spawn work(1)
    LOG[0].append(3)
    try:
        print(sum(check(r) for r in LOG), t.join())
    except BadRow as e: print(e.row)
main()
