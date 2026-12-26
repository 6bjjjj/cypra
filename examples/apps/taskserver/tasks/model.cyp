# What a task is, how it looks as JSON and which input is accepted.
import json

MAX_TITLE = 200
PRIORITIES = "low, normal, high"       # text, because threads may only share constants that cannot change

class ValidationError(Exception):
    fields: dict[str, str] = {}

class NotFound(Exception): pass

class Task:
    id: int
    title: str
    done: bool = False
    priority: str = "normal"
    tags: list[str] = []

    def to_json(self) -> json.Value:
        return json.of({"id": json.of(self.id), "title": json.of(self.title), "done": json.of(self.done),
                        "priority": json.of(self.priority), "tags": json.of(self.tags)})

def task_from_json(v: json.Value) -> Task:
    return Task(v["id"].as_int(), v["title"].as_str(), v["done"].as_bool(), v["priority"].as_str(), [t.as_str() for t in v["tags"]])

# The fields a client sent, all optional. Unknown names and wrong types are collected and reported together.
class Changes:
    title: str? = None
    done: bool? = None
    priority: str? = None
    tags: list[str]? = None

def parse_changes(text, need_title=False):
    errors: dict[str, str] = {}
    try:
        body = json.loads(text)
    except json.JSONDecodeError as e:
        raise ValidationError("the body is not valid JSON", fields={"body": str(e)})
    if body.kind() != "object":
        raise ValidationError("the body must be an object", fields={"body": f"got {body.kind()}"})
    c = Changes()
    for name, value in body.items():
        match (name, value):
            case ("title", json.Value.Str(s)):
                s = s.strip()
                if not s: errors[name] = "must not be empty"
                elif len(s) > MAX_TITLE: errors[name] = f"longer than {MAX_TITLE} characters"
                else: c.title = s
            case ("done", json.Value.Bool(b)): c.done = b
            case ("priority", json.Value.Str(s)):
                if s in PRIORITIES.split(", "): c.priority = s
                else: errors[name] = f"must be one of {PRIORITIES}"
            case ("tags", json.Value.List(items)):
                try: c.tags = [t.as_str() for t in items]
                except TypeError as e: errors[name] = str(e)
            case ("title" | "done" | "priority" | "tags", _): errors[name] = f"wrong type: {value.kind()}"
            case _: errors[name] = "unknown field"
    if need_title and c.title is None and "title" not in errors: errors["title"] = "is required"
    if errors: raise ValidationError("invalid task", fields=errors)
    return c

test "parse_changes":
    c = parse_changes('{"title": " Buy bread ", "tags": ["home"], "done": true}', need_title=True)
    assert c.title == "Buy bread" and c.tags == ["home"] and c.done == True and c.priority is None
    try:
        parse_changes('{"done": 1, "tags": [1], "x": null, "priority": "urgent"}', need_title=True)
        assert False
    except ValidationError as e:
        assert sorted(e.fields) == ["done", "priority", "tags", "title", "x"]
