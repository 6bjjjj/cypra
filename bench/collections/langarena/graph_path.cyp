# Graph::BFS, Graph::DFS and Graph::AStar: the length of the shortest path from the first to the last vertex of a random graph, by
# breadth-first search, by depth-first search that gives up paths longer than the best one, and by A* with a distance estimate
from collections import deque
from heapq import heappush, heappop
from bench import Benchmark, config_i64, run_benchmarks
from helper import next_int

FAR = 2147483647

class Graph:
    vertices: int
    jumps: int
    jump_len: int
    adj: list[list[i32]]

    def __init__(self, vertices: int, jumps: int, jump_len: int):
        self.vertices = vertices
        self.jumps = jumps
        self.jump_len = jump_len
        self.adj = [[] for _ in range(vertices)]

    def add_edge(self, u: int, v: int):
        if u < len(self.adj) and v < len(self.adj):
            self.adj[u].append(i32(v))
            self.adj[v].append(i32(u))

    def generate_random(self):
        for i in range(1, self.vertices): self.add_edge(i, i - 1)
        for v in range(self.vertices):
            for _ in range(next_int(self.jumps)):
                u = v + next_int(self.jump_len) - self.jump_len // 2
                if 0 <= u < self.vertices and u != v: self.add_edge(v, u)

# What the three searches share
class GraphPath(Benchmark):
    def prepare(self):
        self.graph = Graph(config_i64(self.name, "vertices"), config_i64(self.name, "jumps"), config_i64(self.name, "jump_len"))
        self.graph.generate_random()

    # The number of edges between two vertices, or -1
    def shortest_path(self, start: int, target: int) -> int: raise NotImplementedError("shortest_path")

    def run(self, iteration: int): self.result +%= u32(self.shortest_path(0, self.graph.vertices - 1) & 0xFFFFFFFF)

class BFS(GraphPath):
    def shortest_path(self, start: int, target: int) -> int:
        if start == target: return 0
        visited = [False] * self.graph.vertices
        visited[start] = True
        queue = deque([(start, 0)])
        while queue:
            v, dist = queue.popleft()
            for neighbor in self.graph.adj[v]:
                if neighbor == target: return dist + 1
                if not visited[neighbor]:
                    visited[neighbor] = True
                    queue.append((int(neighbor), dist + 1))
        return -1

class DFS(GraphPath):
    def shortest_path(self, start: int, target: int) -> int:
        if start == target: return 0
        visited = [False] * self.graph.vertices
        stack = [(start, 0)]
        best = FAR
        while stack:
            v, dist = stack.pop()
            if visited[v] or dist >= best: continue
            visited[v] = True
            for neighbor in self.graph.adj[v]:
                if neighbor == target: best = min(best, dist + 1)
                elif not visited[neighbor]: stack.append((int(neighbor), dist + 1))
        return -1 if best == FAR else best

class AStar(GraphPath):
    def heuristic(self, v: int, target: int) -> int: return target - v

    def shortest_path(self, start: int, target: int) -> int:
        if start == target: return 0
        g_score = [FAR] * self.graph.vertices
        best_f = [FAR] * self.graph.vertices
        g_score[start] = 0
        best_f[start] = self.heuristic(start, target)
        open_set = [(best_f[start], start)]          # a heap: the smallest estimate comes first, then the smallest vertex
        while open_set:
            _, v = heappop(open_set)
            if v == target: return g_score[v]
            for neighbor in self.graph.adj[v]:
                tentative_g = g_score[v] + 1
                if tentative_g < g_score[neighbor]:
                    g_score[neighbor] = tentative_g
                    f_new = tentative_g + self.heuristic(int(neighbor), target)
                    if f_new < best_f[neighbor]:
                        best_f[neighbor] = f_new
                        heappush(open_set, (f_new, int(neighbor)))
        return -1

def benchmarks() -> dict[str, Benchmark]: return {"Graph::BFS": BFS(), "Graph::DFS": DFS(), "Graph::AStar": AStar()}
if __name__ == "__main__": run_benchmarks(benchmarks())
