# search over a constant graph; a path grows with +
GRAPH = {"a": ["b", "c"], "b": ["d"], "c": ["d"], "d": []}
ROUTE = ["a"]
def degree(n: str) -> int: return len(GRAPH[n]) + len(ROUTE)
def main():
    ts = [spawn degree(n) for n in ["a", "b"]]
    path = ROUTE + ["b"]
    while path[-1] != "d": path.append(GRAPH[path[-1]][0])
    print([t.join() for t in ts], path)
main()
