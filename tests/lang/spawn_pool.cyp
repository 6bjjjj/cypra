class Job:
    def __init__(self, id: int, data: list[int]):
        self.id = id
        self.data = data
        self.result = 0
WEIGHTS = {"a": [1, 2, 3], "b": [4, 5, 6]}
JOBS: list[Job] = []
RESULTS: dict[int, list[int]] = {}
def worker(todo: Channel[Job], done: Channel[Job]) -> int:
    n = 0
    for j in todo:
        w = WEIGHTS["a" if j.id % 2 == 0 else "b"]
        j.result = sum(x * y for x, y in zip(j.data, w))
        done.send(j)
        n += 1
    return n
def main():
    todo = Channel[Job](8)
    done = Channel[Job](64)
    ws = [spawn worker(todo, done) for _ in range(4)]
    for i in range(20):
        j = Job(i, [i, i + 1, i + 2])
        JOBS.append(j)
        todo.send(j)
    todo.close()
    n = sum(w.join() for w in ws)
    done.close()
    for j in done:
        JOBS[j.id].result = j.result
        RESULTS.setdefault(j.id % 3, []).append(j.result)
    print(n, [j.result for j in JOBS], sorted(RESULTS[0]))
main()
