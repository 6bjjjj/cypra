# What a command line can do. The first word selects a built-in action; everything else goes to the shell.
import os
import subprocess
from .errors import TaskFailed
from .graph import Task

struct Work:
    task: Task
    words: list[str]
    def inputs(self): return self.words if self.words else self.task.inputs
    def write(self, text):
        folder = os.path.dirname(self.task.name)
        if folder: os.makedirs(folder, exist_ok=True)
        with open(self.task.name, "w") as f: f.write(text)

type Action = fn(Work) -> str

def read(path):
    with open(path) as f: return f.read()

def concat(w):
    w.write("".join(read(p) for p in w.inputs()))
    return ""
def upper(w):
    w.write("".join(read(p).upper() for p in w.inputs()))
    return ""
def count(w):
    text = "".join(read(p) for p in w.inputs())
    w.write(f"{text.count(chr(10))} lines, {len(text.split())} words, {len(text)} characters\n")
    return ""
def echo(w): return " ".join(w.words) + "\n"
def fail(w) -> str: raise OSError(" ".join(w.words))

def builtin_actions() -> dict[str, Action]:
    return {"concat": concat, "upper": upper, "count": count, "echo": echo, "fail": fail}

def execute(task, actions):
    output = ""
    for command in task.commands:
        words = command.split()
        action = actions.get(words[0])
        try:
            if action: output += action(Work(task, words[1:]))
            else: output += subprocess.shell(command, check=True).stdout
        except subprocess.CalledProcessError as e:
            raise TaskFailed(f"{command}: exit code {e.returncode}", task=task.name, output=output + e.stdout + e.stderr)
        except OSError as e:
            raise TaskFailed(f"{command}: {e}", task=task.name, output=output)
    return output
