# list[list[i32]], a list per vertex
from rng import xs_next, xs_mod
V = 1000000                              # BENCH_N
DEG = 8
SOURCES = 4

# The sum of the distances from the source to every vertex that can be reached
def bfs(adj: list[list[i32]], dist: list[i32], queue: list[i32], source: int) -> int:
    for v in range(V): dist[v] = -1
    dist[source] = 0
    queue.clear()
    queue.append(i32(source))
    total = 0
    for u in queue:                      # the queue grows while the loop walks it
        d = dist[u]
        total += d
        for w in adj[u]:
            if dist[w] < 0:
                dist[w] = d + 1
                queue.append(w)
    return total

def main():
    adj: list[list[i32]] = [[] for _ in range(V)]
    r: u64 = 12345
    for _ in range(V * DEG):
        r = xs_next(r)
        adj[xs_mod(r, V)].append(i32(xs_mod(r >> 24, V)))

    dist: list[i32] = [-1] * V
    queue: list[i32] = []
    total = 0
    seed: u64 = 999
    for _ in range(SOURCES):
        seed = xs_next(seed)
        total += bfs(adj, dist, queue, xs_mod(seed, V))
    print(V + V * DEG)
    print(total)
main()
