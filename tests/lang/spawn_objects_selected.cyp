class Task:
    def __init__(self, id: int, deps: list[int]):
        self.id = id
        self.deps = deps
        self.note = ""
PLAN = [Task(1, []), Task(2, [1])]
READY: list[Task] = []
def cost(k: int) -> int: return sum(len(t.deps) for t in PLAN) + k
def main():
    ts = [spawn cost(k) for k in range(3)]
    for t in PLAN:
        if not t.deps: READY.append(t)
    print([t.join() for t in ts], [t.id for t in READY])
main()
