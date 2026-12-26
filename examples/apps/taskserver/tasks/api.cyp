# The HTTP side. Every connection is served by a thread of its own, and threads share no memory. So one more thread owns
# the store: a handler sends it a function through a channel and waits for the answer. Requests are applied one after the
# other, which is also what makes "read, change, save" safe.
import http
import json
import os
import tempfile
from .model import NotFound, ValidationError, parse_changes
from .store import TaskStore

type Handler = fn(http.Request, TaskStore) -> http.Response

struct Job:
    action: fn(TaskStore) -> http.Response
    reply: Channel[http.Response]

def own_store(store: TaskStore, jobs: Channel[Job]):
    for job in jobs: job.reply.send(answer(job.action, store))

def answer(action, store):
    try: return action(store)
    except NotFound as e: return problem(404, str(e))
    except ValidationError as e: return problem(422, e.message, e.fields)

def show(x, status=200): return http.json(json.dumps(x, ensure_ascii=False), status)
def problem(status, message, fields: dict[str, str] = {}):
    return show({"error": json.of(message), "fields": json.of(fields)}, status)

# ---------------------------------------------------------------- the handlers

def task_id(req):
    try: return int(req.params["id"])
    except ValueError: raise NotFound(f"there is no task {req.params['id']}")

def query_int(req, name, default):
    text = req.query.get(name)
    if text is None: return default
    try: return max(0, int(text))
    except ValueError: raise ValidationError("invalid query", fields={name: f"not a number: {text!r}"})

def list_tasks(req, store):
    done = {"true": True, "false": False}.get(req.query.get("done", ""))
    found = store.find(done, req.query.get("tag", ""), req.query.get("q", ""))
    start, limit = query_int(req, "offset", 0), query_int(req, "limit", 20)
    return show({"total": json.of(len(found)), "items": json.of(found[start:start + limit])})

def create_task(req, store): return show(store.create(parse_changes(req.text, need_title=True)), 201)
def get_task(req, store): return show(store.get(task_id(req)))
def change_task(req, store): return show(store.update(task_id(req), parse_changes(req.text)))
def delete_task(req, store):
    store.delete(task_id(req))
    return http.Response(204)

def make_server(jobs: Channel[Job], port=0):
    # Runs a handler on the thread that owns the store.
    def on_store(handler: Handler):
        def forward(req):
            reply = Channel[http.Response](1)
            jobs.send(Job(lambda store: handler(req, store), reply))
            return reply.recv()!
        return forward
    app = http.Server(port=port)
    app.get("/tasks", on_store(list_tasks))
    app.post("/tasks", on_store(create_task))
    app.get("/tasks/{id}", on_store(get_task))
    app.patch("/tasks/{id}", on_store(change_task))
    app.delete("/tasks/{id}", on_store(delete_task))
    app.get("/health", lambda req: http.text("ok"))
    return app

# ---------------------------------------------------------------- the service: two threads and what connects them

def _serve(app): app.serve_forever()

class Service:
    def __init__(self, path: str, port: int = 0):
        store = TaskStore(path)             # here, so that a damaged file is reported to the caller
        self.jobs = Channel[Job](64)
        self.app = make_server(self.jobs, port)
        self.owner = spawn own_store(store, self.jobs)
        self.server = spawn _serve(self.app)
    @property
    def url(self): return self.app.url
    # Waits until the server is stopped.
    def wait(self): self.server.join()
    def stop(self):
        self.app.close()
        self.server.join()
        self.jobs.close()
        self.owner.join()
    def __enter__(self): return self
    def __exit__(self): self.stop()

test "the API over HTTP":
    with tempfile.TemporaryDirectory() as d:
        with Service(os.path.join(d, "t.json")) as service:
            u = service.url + "/tasks"
            assert http.get(u).text == '{"total": 0, "items": []}'
            r = http.post(u, json='{"title": "First task", "tags": ["a"]}')
            assert r.status == 201 and json.loads(r.text)["id"].as_int() == 1
            assert http.patch(u + "/1", json='{"done": true}').text.count("true") == 1
            assert json.loads(http.get(u, params={"done": "true", "tag": "a"}).text)["total"].as_int() == 1
            assert http.get(u, params={"limit": "-5"}).status == 200 and http.get(u, params={"limit": "x"}).status == 422
            assert http.post(u, json="{}").text == '{"error": "invalid task", "fields": {"title": "is required"}}'
            assert http.delete(u + "/1").status == 204 and http.delete(u + "/1").status == 404 and http.get(u + "/x").status == 404

def _add(url: str, n: int):
    with http.Session() as s:
        for i in range(n): s.post(url + "/tasks", json='{"title": "x"}').raise_for_status()
test "no change is lost when several clients write":
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "t.json")
        with Service(path) as service:
            clients = [spawn _add(service.url, 25) for _ in range(6)]
            for c in clients: c.join()
        assert len(TaskStore(path).find()) == 150

test "a damaged file is reported":
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "t.json")
        with open(path, "w") as f: f.write('{"next_id": 1, "tasks": [')
        try:
            Service(path)
            assert False
        except ValueError as e: assert "line 1" in e.message
