# A small REST service that keeps a to-do list in a JSON file.
#
#   main.cyp serve FILE [PORT]          runs the service (port 8000)
#   main.cyp demo                       starts it on a free port, talks to it and shows the answers
#   main.cyp load CLIENTS REQUESTS      several clients at the same time
import http
import json
import os
import sys
import tempfile
import time
from tasks.api import Service

def demo():
    with tempfile.TemporaryDirectory() as d:
        path = os.path.join(d, "tasks.json")
        with Service(path) as service:
            u = service.url
            def show(r): print(r.status, r.text)
            show(http.get(u + "/health"))
            show(http.get(u + "/tasks"))
            show(http.post(u + "/tasks", json='{"title": "Buy bread", "tags": ["home", "shop"]}'))
            show(http.post(u + "/tasks", json='{"title": "Write the report", "priority": "high"}'))
            show(http.post(u + "/tasks", json='{"title": "  ", "due": 3}'))
            show(http.post(u + "/tasks", json='{"title": '))
            show(http.post(u + "/tasks", json='[]'))
            show(http.patch(u + "/tasks/2", json='{"done": true, "tags": ["work"]}'))
            show(http.patch(u + "/tasks/99", json='{"done": true}'))
            show(http.get(u + "/tasks", params={"tag": "work"}))
            show(http.get(u + "/tasks", params={"q": "BREAD", "limit": "1"}))
            show(http.get(u + "/tasks", params={"limit": "x"}))
            show(http.get(u + "/tasks/abc"))
            show(http.delete(u + "/tasks/1"))
            show(http.get(u + "/tasks/1"))
            show(http.put(u + "/tasks/1"))
        with open(path) as f: print(f.read())
        with Service(path) as service:
            print(json.loads(http.get(service.url + "/tasks").text)["total"])

def client(url, number, requests):
    done = 0
    with http.Session() as s:
        for i in range(requests):
            r = s.post(url + "/tasks", json=json.dumps({"title": f"{number}/{i}"}))
            r.raise_for_status()
            id = json.loads(r.text)["id"].as_int()
            if s.delete(f"{url}/tasks/{id}").status == 204: done += 1
            if s.get(url + "/tasks", params={"limit": "0"}).ok: done += 1
    return done

def load(clients, requests):
    with tempfile.TemporaryDirectory() as d:
        with Service(os.path.join(d, "tasks.json")) as service:
            start = time.perf_counter()
            tasks = [spawn client(service.url, n, requests) for n in range(clients)]
            total = sum(t.join() for t in tasks)
            seconds = time.perf_counter() - start
            left = json.loads(http.get(service.url + "/tasks").text)["total"].as_int()
            print(total == 2 * clients * requests, left)
            eprint(f"{3 * clients * requests / seconds:.0f} requests/s")

def main():
    match sys.argv[1:]:
        case ["demo"]: demo()
        case ["load", clients, requests]: load(int(clients), int(requests))
        case ["serve", path, *rest]:
            try:
                with Service(path, int(rest[0]) if rest else 8000) as service:
                    print("listening on", service.url, "(stop with Ctrl+C)")
                    service.wait()
            except (OSError, ValueError) as e: sys.exit(f"cannot start: {e}")       # the port is taken, the file is damaged...
        case _: sys.exit("usage: main.cyp serve FILE [PORT] | demo | load CLIENTS REQUESTS")
