# main: a helper that keeps what it gets, once with the table and once with a list that grows
TABLE = [1, 2, 3]
class History:
    def __init__(self): self.all: list[list[int]] = []
HIST = History()
def show(title: str, xs: list[int]) -> list[int]:
    HIST.all.append(xs)
    print(title, xs)
    return xs
def work(k: int) -> int: return TABLE[k]
def main():
    ts = [spawn work(k) for k in range(3)]
    show("table", TABLE)
    show("mine", [4]).append(5)
    print([t.join() for t in ts])
main()
