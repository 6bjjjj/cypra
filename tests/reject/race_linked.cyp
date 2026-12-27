# error: spawned code uses the global variable 'ROWS'
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
class Node:
    def __init__(self, r: list[int], next: Node?):
        self.r = r
        self.next = next
def main():
    t = spawn work()
    n = Node(ROWS[0], Node(ROWS[1], None))
    while n is not None:
        n.r.append(1)
        n = n.next
    print(t.join())
main()
