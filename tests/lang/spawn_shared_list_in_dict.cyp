ROOMS = {"hall": ["kitchen", "yard"], "yard": ["hall"]}
PATHS: dict[str, list[str]] = {}
def work(name: str) -> int: return len(ROOMS[name])
t = spawn work("hall")
PATHS["start"] = ROOMS["hall"]
print(t.join(), PATHS)
