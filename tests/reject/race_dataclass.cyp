# error: spawned code uses the global variable 'ROWS'
from dataclasses import dataclass
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
@dataclass
class Bag:
    r: list[int]
def main():
    t = spawn work()
    b = Bag(ROWS[0])
    b.r.append(1)
    print(t.join())
main()
