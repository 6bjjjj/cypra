# taskserver: a REST service with a file-backed store

A to-do list over HTTP: routing, JSON in and out, validation with readable errors, and a store that survives restarts.

```
cypra run main.cyp demo                  starts it on a free port, sends requests and prints the answers
cypra run main.cyp serve tasks.json      runs it on http://127.0.0.1:8000
cypra run main.cyp load 8 300            8 clients at the same time, 300 rounds each
```

| Request | Answer |
|---|---|
| `GET /tasks?done=true&tag=home&q=text&offset=0&limit=20` | `{"total": n, "items": [...]}` |
| `POST /tasks` with `{"title": "Buy bread", "tags": ["home"], "priority": "high"}` | 201 and the task |
| `GET /tasks/1`, `PATCH /tasks/1` with some of the fields | the task |
| `DELETE /tasks/1` | 204 |

Wrong input gives 422 with a reason for every field, an unknown task 404.

`http.Server` runs every connection on its own thread, and Cypra threads share no memory. One thread therefore owns the
store. A handler sends it a function through a channel and waits for the answer (`on_store` in `tasks/api.cyp`), so changes
never overlap and no lock is needed.

| File | Content |
|---|---|
| `main.cyp` | command line, demo and load test |
| `tasks/model.cyp` | the task, its JSON form, validation |
| `tasks/store.cyp` | the tasks in memory and in a JSON file |
| `tasks/api.cyp` | routes, handlers and the threads |

Tests: `cypra test tasks/model.cyp`, and the same for `tasks/store.cyp` and `tasks/api.cyp`.
