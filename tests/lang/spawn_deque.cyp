from collections import deque, defaultdict, Counter
DIRS = [[0, 1], [1, 0], [0, -1], [-1, 0]]
MAZE = ["..#", "...", "#.."]
QUEUE = deque([[0, 0]])
COUNTS = Counter()
GROUPS = defaultdict(list)
def bfs(sx: int, sy: int) -> int:
    q = deque([[sx, sy]])
    seen = {(sx, sy)}
    while q:
        c = q.popleft()
        for d in DIRS:
            x, y = c[0] + d[0], c[1] + d[1]
            if 0 <= x < 3 and 0 <= y < 3 and MAZE[y][x] == "." and (x, y) not in seen:
                seen.add((x, y))
                q.append([x, y])
    return len(seen)
def main():
    ts = [spawn bfs(0, 0), spawn bfs(1, 1)]
    while QUEUE:
        c = QUEUE.popleft()
        for d in DIRS[:2]:
            if c[0] + d[0] < 3 and c[1] + d[1] < 3: QUEUE.append([c[0] + d[0], c[1] + d[1]])
        COUNTS[c[0]] += 1
        GROUPS[c[0]].append(c[1])
    print([t.join() for t in ts], COUNTS[0], len(GROUPS))
main()
