# error: spawned code uses the global variable 'ROWS'
from dataclasses import dataclass, replace
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
@dataclass
class Bag:
    r: list[int]
    k: int
def main():
    t = spawn work()
    b = replace(Bag(ROWS[0], 1), k=2)
    b.r.append(1)
    print(t.join())
main()
