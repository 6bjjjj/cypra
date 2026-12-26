# Breadth-first search and Dijkstra's shortest paths on a random graph of 200,000 nodes stored as adjacency lists.
import heapq
from collections import deque

INF = 10**18


class Random:
    """The minimal standard generator of Park and Miller: every version of this program draws the same numbers."""

    def __init__(self, seed):
        self.state = seed

    def next(self):
        self.state = self.state * 48271 % 2147483647
        return self.state


def make_graph(n, m, rng):
    """n nodes and m random undirected edges with weights from 1 to 100, as lists of (neighbour, weight)."""
    adj = [[] for _ in range(n)]
    for _ in range(m):
        u = rng.next() % n
        v = rng.next() % n
        w = 1 + rng.next() % 100
        adj[u].append((v, w))
        adj[v].append((u, w))
    return adj


def bfs(adj, source):
    dist = [-1] * len(adj)
    dist[source] = 0
    queue = deque([source])
    while queue:
        u = queue.popleft()
        for v, _ in adj[u]:
            if dist[v] < 0:
                dist[v] = dist[u] + 1
                queue.append(v)
    return dist


def dijkstra(adj, source):
    dist = [INF] * len(adj)
    dist[source] = 0
    heap = [(0, source)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist[u]:
            continue
        for v, w in adj[u]:
            nd = d + w
            if nd < dist[v]:
                dist[v] = nd
                heapq.heappush(heap, (nd, v))
    return dist


def main():
    n, m = 200_000, 1_000_000
    adj = make_graph(n, m, Random(2024))
    for source in range(0, n, 25_000):
        dist = bfs(adj, source)
        reached = [d for d in dist if d >= 0]
        print(f"bfs from {source}: reached {len(reached)}, eccentricity {max(reached)}, total distance {sum(reached)}")
    for source in (0, 1, 2):
        dist = dijkstra(adj, source)
        reached = [d for d in dist if d < INF]
        print(f"dijkstra from {source}: reached {len(reached)}, farthest {max(reached)}, total distance {sum(reached)}")
