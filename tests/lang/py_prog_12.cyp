import json
import os
import re

log = """2024-01-05 10:00:01 INFO server started
2024-01-05 10:00:05 ERROR disk full on /dev/sda1
2024-01-05 10:01:00 WARNING cpu at 91%
2024-01-06 09:00:00 INFO user=ali logged in
2024-01-06 09:05:00 ERROR timeout after 30s
bad line
"""
pattern = re.compile(r"(\d{4}-\d{2}-\d{2}) (\d{2}:\d{2}:\d{2}) (\w+) (.*)")
entries = []
for line in log.splitlines():
    m = pattern.match(line)
    if not m:
        print("skipping:", line)
        continue
    date, time, level, msg = m.groups()
    entries.append({"date": date, "time": time, "level": level, "msg": msg})

counts = {}
for e in entries:
    counts[e["level"]] = counts.get(e["level"], 0) + 1
print(counts)
by_day = {}
for e in entries:
    by_day.setdefault(e["date"], []).append(e["msg"])
for day in sorted(by_day):
    print(day, len(by_day[day]), by_day[day][0])
errors = [e["msg"] for e in entries if e["level"] == "ERROR"]
print(errors)
print(re.sub(r"\d+", "#", errors[1]), re.findall(r"[a-z]+", "ab1cd2"))
m = re.search(r"user=(\w+)", log)
if m:
    print(m.group(1), m.start() > 0)
data = {"name": "Cypra", "tags": ["fast", "safe"], "n": 3, "ok": True, "none": None}
text = json.dumps(data)
print(text)
back = json.loads(text)
print(back["tags"][1], back["n"] + 1, back["ok"])
print(json.dumps({"b": 1, "a": [1, 2]}, sort_keys=True, indent=2))
print(os.path.join("a", "b.txt").replace("\\", "/"), os.path.splitext("x.tar.gz"), os.path.basename("/tmp/z.py"))
