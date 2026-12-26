# Remembers from what every target was made last time, so that unchanged ones are skipped.
import hashlib
import json
import os

def file_hash(path): return hashlib.file_digest(path, "sha256").hexdigest()

class Cache:
    def __init__(self, path: str):
        self.path = path
        self.made: dict[str, str] = {}
        if os.path.exists(path):
            try:
                with open(path) as f: self.made = {k: v.as_str() for k, v in json.load(f).items()}
            except (ValueError, TypeError) as e:
                eprint(f"warning: {path} is damaged and ignored: {e}")

    # A hash of everything the target depends on: the commands and the content of the inputs.
    def fingerprint(self, task):
        parts = task.commands + [f"{name} {file_hash(name)}" for name in task.inputs if os.path.isfile(name)]
        return hashlib.sha256("\n".join(parts).encode()).hexdigest()

    def fresh(self, task):
        return not task.phony and os.path.exists(task.name) and self.made.get(task.name) == self.fingerprint(task)

    def record(self, task): self.made[task.name] = self.fingerprint(task)
    def forget(self, task): self.made.pop(task.name, None)

    def save(self):
        with open(self.path, "w") as f: json.dump(self.made, f, indent=1, ensure_ascii=False)
