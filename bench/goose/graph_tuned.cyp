# CSR in two passes, u32 arrays
from rng import xs_next, xs_mod
V = 1000000                              # BENCH_N
DEG = 8
E = V * DEG
SOURCES = 4

# The edges of vertex u end at ends[start[u]:start[u + 1]]. The queue has room for every vertex, which enters it once at most.
def bfs(start: list[u32], ends: list[u32], dist: list[i32], queue: list[u32], source: int) -> int:
    for v in range(V): dist[v] = -1
    dist[source] = 0
    queue[0] = u32(source)
    head, tail, total = 0, 1, 0
    while head < tail:
        u = int(queue[head])
        head += 1
        d = dist[u]
        total += d
        for k in range(start[u], start[u + 1]):
            w = ends[k]
            if dist[w] < 0:
                dist[w] = d + 1
                queue[tail] = w
                tail += 1
    return total

def main():
    sources: list[u32] = [0] * E
    targets: list[u32] = [0] * E
    r: u64 = 12345
    for e in range(E):
        r = xs_next(r)
        sources[e] = u32(xs_mod(r, V))
        targets[e] = u32(xs_mod(r >> 24, V))
    # The first pass counts the edges of every vertex, the second one puts them side by side.
    start: list[u32] = [0] * (V + 1)
    for u in sources: start[u + 1] += 1
    for v in range(V): start[v + 1] += start[v]
    ends: list[u32] = [0] * E
    place = start.copy()
    for e in range(E):
        u = sources[e]
        k = place[u]
        place[u] = k + 1
        ends[k] = targets[e]

    dist: list[i32] = [-1] * V
    queue: list[u32] = [0] * V
    total = 0
    seed: u64 = 999
    for _ in range(SOURCES):
        seed = xs_next(seed)
        total += bfs(start, ends, dist, queue, xs_mod(seed, V))
    print(V + E)
    print(total)
main()
