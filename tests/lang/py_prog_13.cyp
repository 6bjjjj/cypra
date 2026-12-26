from collections import deque
import heapq

graph = {
    "A": ["B", "C"],
    "B": ["D"],
    "C": ["D", "E"],
    "D": ["F"],
    "E": ["F"],
    "F": [],
}

def bfs(graph, start):
    visited = {start}
    queue = deque([start])
    order = []
    while queue:
        node = queue.popleft()
        order.append(node)
        for nb in graph[node]:
            if nb not in visited:
                visited.add(nb)
                queue.append(nb)
    return order

def dfs(graph, node, visited=None):
    if visited is None:
        visited = set()
    visited.add(node)
    result = [node]
    for nb in graph[node]:
        if nb not in visited:
            result.extend(dfs(graph, nb, visited))
    return result

def dijkstra(graph, start):
    dist = {start: 0}
    prev = {}
    heap = [(0, start)]
    while heap:
        d, u = heapq.heappop(heap)
        if d > dist.get(u, float("inf")):
            continue
        for v, w in graph[u].items():
            nd = d + w
            if nd < dist.get(v, float("inf")):
                dist[v] = nd
                prev[v] = u
                heapq.heappush(heap, (nd, v))
    return dist, prev

def path(prev, target):
    out = [target]
    while target in prev:
        target = prev[target]
        out.append(target)
    return out[::-1]

def topo(graph):
    indeg = {n: 0 for n in graph}
    for n in graph:
        for m in graph[n]:
            indeg[m] += 1
    ready = [n for n in graph if indeg[n] == 0]
    out = []
    while ready:
        n = ready.pop()
        out.append(n)
        for m in graph[n]:
            indeg[m] -= 1
            if indeg[m] == 0:
                ready.append(m)
    return out

print(bfs(graph, "A"))
print(dfs(graph, "A"))
weighted = {"A": {"B": 1, "C": 4}, "B": {"C": 2, "D": 5}, "C": {"D": 1}, "D": {}}
dist, prev = dijkstra(weighted, "A")
print(dist, path(prev, "D"))
print(topo(graph))

def all_paths(g, a, b, path=[]):
    path = path + [a]
    if a == b:
        return [path]
    res = []
    for n in g[a]:
        for p in all_paths(g, n, b, path):
            res.append(p)
    return res
print(all_paths(graph, "A", "F"))
