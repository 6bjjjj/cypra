
people = [
    {"name": "Ali", "age": 30, "langs": ["py", "c"]},
    {"name": "Sara", "age": 25, "langs": []},
    {"name": "Omar", "age": 41, "langs": ["go"]},
]
for p in people:
    print(p["name"], p["age"] + 1, len(p["langs"]))
people.sort(key=lambda p: p["age"])
print([p["name"] for p in people])
total = 0
for p in people:
    total += p["age"]
print(total, total / len(people))
adults = [p for p in people if p["age"] > 28]
print(adults)
print(f"{people[0]['name']:<10}|{people[0]['age']:>5}|")
row = ["Ali", 30, 1.5, None, True]
print(row, len(row), row[1] * 2)
for x in row:
    if isinstance(x, str):
        print("text", x.upper())
    elif x is None:
        print("nothing")
    else:
        print(x)
name, age, *rest = row
print(name, age, rest)
config = {"debug": True, "level": 3, "path": "/tmp", "ratio": 0.5}
for k, v in config.items():
    print(k, "=", v)
config["level"] += 1
config["new"] = [1, 2]
print(config, config.get("missing"), config.get("level", 0), "debug" in config)
if config["debug"]:
    print("debugging", config["path"] + "/x")
print(max(people, key=lambda p: p["age"])["name"], sum(p["age"] for p in people))
nested = {"user": {"id": 1, "tags": ["a", "b"]}, "ok": True}
print(nested["user"]["tags"][0], nested["user"]["id"] == 1)
nested["user"]["tags"].append("c")
print(nested)
