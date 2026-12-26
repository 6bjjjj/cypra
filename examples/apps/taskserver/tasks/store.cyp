# The tasks, kept in memory and in a JSON file that is replaced as a whole after every change.
import json
import os
import tempfile
from .model import Task, Changes, NotFound, task_from_json, parse_changes

class TaskStore:
    def __init__(self, path: str):
        self.path = path
        self.tasks: dict[int, Task] = {}
        self.next_id = 1
        if os.path.exists(path):
            with open(path) as f: data = json.load(f)
            self.next_id = data["next_id"].as_int()
            for v in data["tasks"]:
                task = task_from_json(v)
                self.tasks[task.id] = task

    def save(self):
        tmp = self.path + ".tmp"
        with open(tmp, "w") as f:
            f.write(json.dumps({"next_id": json.of(self.next_id), "tasks": json.of(list(self.tasks.values()))}, indent=1, ensure_ascii=False))
        os.replace(tmp, self.path)

    def apply(self, task, c):
        task.title = c.title ?? task.title
        task.done = c.done ?? task.done
        task.priority = c.priority ?? task.priority
        task.tags = c.tags ?? task.tags
        self.save()
        return task

    def create(self, c):
        task = Task(self.next_id, "")
        self.tasks[task.id] = task
        self.next_id += 1
        return self.apply(task, c)

    def get(self, id):
        task = self.tasks.get(id)
        if task is None: raise NotFound(f"there is no task {id}")
        return task

    def update(self, id, c): return self.apply(self.get(id), c)

    def delete(self, id):
        self.get(id)
        del self.tasks[id]
        self.save()

    def find(self, done=None, tag="", text=""):
        return [t for t in self.tasks.values()
                if (done is None or t.done == done) and (not tag or tag in t.tags) and text.lower() in t.title.lower()]

test "a store survives reopening":
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "tasks.json")
        s = TaskStore(path)
        a = s.create(parse_changes('{"title": "one", "tags": ["x"]}'))
        b = s.create(parse_changes('{"title": "zwei ü"}'))
        s.update(b.id, parse_changes('{"done": true}'))
        s.delete(a.id)
        s = TaskStore(path)
        assert [t.title for t in s.find()] == ["zwei ü"] and s.next_id == 3
        assert len(s.find(done=False)) == 0 and len(s.find(done=True, text="ZWEI")) == 1
