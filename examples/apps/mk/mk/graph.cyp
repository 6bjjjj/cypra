# Tasks and the order between them.
from collections import deque
from .errors import BuildError, CycleError

class Task:
    name: str                       # the file it makes, or just a name
    inputs: list[str] = []
    commands: list[str] = []
    phony: bool = False             # makes no file, always runs
    line: int = 0

class Graph:
    def __init__(self, tasks: list[Task]):
        self.tasks = {t.name: t for t in tasks}

    def needs(self, name):
        task = self.tasks.get(name)
        return [i for i in task.inputs if i in self.tasks] if task else []

    # The tasks needed for `goals`, dependencies first. Raises CycleError with the names in the circle.
    def order(self, goals):
        done: set[str] = set()
        out: list[str] = []
        path: list[str] = []
        def visit(name):
            if name in done: return
            if name in path: raise CycleError("cycle", cycle=path[path.index(name):] + [name])
            path.append(name)
            for n in self.needs(name): visit(n)
            path.pop()
            done.add(name)
            out.append(name)
        for g in goals:
            if g not in self.tasks:
                close = [t for t in self.tasks if t.startswith(g[:2])]
                raise BuildError(f"no task {g!r}" + (f", did you mean {close[0]!r}?" if close else ""))
            visit(g)
        return out

    # Groups of tasks that could run at the same time.
    def levels(self, goals):
        depth: dict[str, int] = {}
        for name in self.order(goals):
            depth[name] = max((depth[n] + 1 for n in self.needs(name)), default=0)
        groups = [[] for _ in range(max(depth.values(), default=-1) + 1)]
        for name, d in depth.items(): groups[d].append(name)
        return groups

    # What depends on `name`, directly or not.
    def affected(self, name):
        found = {name}
        queue = deque([name])
        while queue:
            n = queue.popleft()
            for t in self.tasks.values():
                if n in t.inputs and t.name not in found:
                    found.add(t.name)
                    queue.append(t.name)
        return found - {name}

def _graph(text):
    return Graph([Task(line.split(":")[0].strip(), line.split(":")[1].split()) for line in text.strip().splitlines()])

test "order and levels":
    g = _graph("""
        app: a.o b.o
        a.o: a.c x.h
        b.o: b.c x.h
        x.h: gen
        gen:
    """)
    assert g.order(["app"]) == ["gen", "x.h", "a.o", "b.o", "app"]
    assert g.levels(["app"]) == [["gen"], ["x.h"], ["a.o", "b.o"], ["app"]]
    assert g.affected("x.h") == {"a.o", "b.o", "app"}
    assert g.levels([]) == []

test "cycles are named":
    g = _graph("a: b\nb: c\nc: d b\nd:")
    try:
        g.order(["a"])
        assert False
    except CycleError as e:
        assert str(e) == "circular dependency: b -> c -> b"
