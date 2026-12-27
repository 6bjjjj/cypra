# error: spawned code uses the global variable 'ROWS'
import heapq
ROWS = [[1], [2]]
def work() -> int: return sum(len(r) for r in ROWS)
def main():
    t = spawn work()
    h: list[list[int]] = []
    heapq.heappush(h, ROWS[0])
    heapq.heappop(h).append(1)
    print(t.join())
main()
