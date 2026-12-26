# Runs the tasks of a graph on several threads, each as soon as everything it depends on is there.
#
# The threads share nothing: each has its own copies of the tasks, takes work out of one channel and puts reports into
# another. Only the main thread touches the graph, the cache and the screen.
import os
import tempfile
from .actions import builtin_actions, execute
from .cache import Cache
from .errors import BuildError, TaskFailed
from .graph import Graph, Task
from .parser import parse

enum Outcome:
    Made(output: str)
    Fresh
    Failed(why: str, output: str)
    Skipped(because: str)

    def kind(self):
        match self:
            case Made(_): return "made"
            case Fresh: return "fresh"
            case Failed(_, _): return "failed"
            case Skipped(_): return "skipped"

struct Report:
    name: str
    outcome: Outcome

class Summary:
    reports: list[Report] = []
    def count(self, kind): return sum(1 for r in self.reports if r.outcome.kind() == kind)
    def names(self, kind): return sorted(r.name for r in self.reports if r.outcome.kind() == kind)
    @property
    def ok(self): return self.count("failed") == 0

# Whatever goes wrong must become a report: the main thread waits for one report per task.
def worker(todo: Channel[Task], reports: Channel[Report]):
    actions = builtin_actions()
    for task in todo:
        outcome = Outcome.Fresh
        try: outcome = Outcome.Made(execute(task, actions))
        except TaskFailed as e: outcome = Outcome.Failed(e.message, e.output)
        except Exception as e: outcome = Outcome.Failed(f"{type(e)}: {e}", "")
        reports.send(Report(task.name, outcome))

class Runner:
    graph: Graph
    cache: Cache
    jobs: int = 4
    keep_going: bool = False
    listener: fn(Report) -> None = lambda r: None       # called for every report, on the main thread

    def run(self, goals):
        order = self.graph.order(goals)
        self.check_inputs(order)
        # Large enough for every task, so that no send() ever waits.
        todo = Channel[Task](len(order) + 1)
        reports = Channel[Report](len(order) + 1)
        threads = [spawn worker(todo, reports) for _ in range(min(self.jobs, len(order)))]

        waiting = {name: len(self.graph.needs(name)) for name in order}     # dependencies that are not there yet
        users = {name: [] for name in order}
        for name in order:
            for n in self.graph.needs(name): users[n].append(name)
        ready = [name for name in order if waiting[name] == 0]
        ended: set[str] = set()
        summary = Summary()
        running = 0

        def finish(name, outcome):
            if name in ended: return            # skipped because of two failures
            ended.add(name)
            report = Report(name, outcome)
            summary.reports.append(report)
            self.listener(report)
            if outcome.kind() in ["made", "fresh"]:
                for u in users[name]:
                    waiting[u] -= 1
                    if waiting[u] == 0: ready.append(u)

        while True:
            while ready and (summary.ok or self.keep_going):
                task = self.graph.tasks[ready.pop(0)]
                if self.cache.fresh(task): finish(task.name, Outcome.Fresh)
                else:
                    todo.send(task)
                    running += 1
            if running == 0: break
            report = reports.recv()!
            running -= 1
            task = self.graph.tasks[report.name]
            if report.outcome.kind() == "failed":
                self.cache.forget(task)
                finish(task.name, report.outcome)
                affected = self.graph.affected(task.name)
                for name in order:
                    if name in affected: finish(name, Outcome.Skipped(f"{task.name} failed"))
            else:
                if not task.phony: self.cache.record(task)
                finish(task.name, report.outcome)
        for name in order: finish(name, Outcome.Skipped("an earlier failure"))
        todo.close()
        for t in threads: t.join()
        return summary

    def check_inputs(self, order):
        for name in order:
            for i in self.graph.tasks[name].inputs:
                if i not in self.graph.tasks and not os.path.exists(i):
                    raise BuildError(f"{name} needs {i}, which does not exist and has no rule")

# ---------------------------------------------------------------- tests, each in a directory of its own

def _in_folder(files: dict[str, str], body: fn() -> None):
    old = os.getcwd()
    with tempfile.TemporaryDirectory() as d:
        os.chdir(d)
        try:
            for name, text in files.items():
                with open(name, "w") as f: f.write(text)
            body()
        finally: os.chdir(old)
def _run(text, goals, jobs=4, keep_going=False):
    cache = Cache("cache.json")
    summary = Runner(Graph(parse(text)), cache, jobs, keep_going).run(goals)
    cache.save()
    return summary
def _read(path):
    with open(path) as f: return f.read()

CHAIN = """
out/c: out/a out/b
    concat
out/a: a
    upper
out/b: b
    upper
"""

test "only what changed is made again":
    def body():
        assert _run(CHAIN, ["out/c"]).names("made") == ["out/a", "out/b", "out/c"]
        assert _read("out/c") == "ONEÜ"
        assert _run(CHAIN, ["out/c"]).names("fresh") == ["out/a", "out/b", "out/c"]
        with open("b", "w") as f: f.write("two")
        s = _run(CHAIN, ["out/c"])
        assert s.names("fresh") == ["out/a"] and s.names("made") == ["out/b", "out/c"] and _read("out/c") == "ONETWO"
        os.remove("out/a")
        s = _run(CHAIN, ["out/c"])              # the same content as before: nothing else is affected
        assert s.names("made") == ["out/a"] and s.names("fresh") == ["out/b", "out/c"]
        assert _run(CHAIN.replace("concat", "count"), ["out/c"]).names("made") == ["out/c"]
    _in_folder({"a": "one", "b": "ü"}, body)

test "failures":
    text = "!all: x y z\n!x:\n  fail one\n!y:\n  fail two\n!z:\n  echo fine\n!last: z\n  echo never"
    def body():
        s = _run(text, ["all"], jobs=2, keep_going=True)
        assert s.names("failed") == ["x", "y"] and s.names("skipped") == ["all"] and s.names("made") == ["z"] and not s.ok
        s = _run(text, ["x", "last"], jobs=1)
        assert s.count("failed") == 1 and "last" in s.names("skipped")
        os.mkdir("folder")                      # an error that no action expects still becomes a report
        assert _run("t: folder\n  upper", ["t"]).names("failed") == ["t"]
        try:
            _run("t: missing\n  upper", ["t"])
            assert False
        except BuildError as e: assert str(e) == "t needs missing, which does not exist and has no rule"
        assert _run("!all:", []).reports == []
    _in_folder({}, body)

test "many tasks on many threads":
    names = [f"t{i}" for i in range(300)]
    text = f"!all: {' '.join(names)}\n" + "".join(f"!{n}: {names[i // 2] if i else ''}\n  echo {n}\n" for i, n in enumerate(names) if i // 2 != i or i == 0)
    s = Runner(Graph(parse(text)), Cache("nowhere"), 16).run(["all"])
    assert s.count("made") == 301
    position = {r.name: i for i, r in enumerate(s.reports)}
    assert all(position[names[i // 2]] < position[names[i]] for i in range(1, 300)) and s.reports[-1].name == "all"
