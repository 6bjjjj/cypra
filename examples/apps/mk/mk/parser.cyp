# The build file:
#
#   name = value                    a variable, used as ${name}
#   target: input input             a file to make and what it is made of
#       command                     indented lines are its commands
#   !target: input                  a phony task: it makes no file and always runs
#   # comment
import re
from .errors import SyntaxProblem
from .graph import Task

VARIABLE = re.compile(r"\$\{(\w+)\}")

class Parser:
    path: str
    given: set[str]
    variables: dict[str, str] = {}
    tasks: list[Task] = []
    number: int = 0

    def fail(self, why) -> Never: raise SyntaxProblem(why, path=self.path, line=self.number)

    def expand(self, text):
        def value(m):
            name = m.group(1)
            if name not in self.variables: self.fail(f"unknown variable {name}")
            return self.variables[name]
        return VARIABLE.sub(value, text)

    def parse(self, text):
        seen = {}
        for i, raw in enumerate(text.splitlines(), 1):
            self.number = i
            line = raw.rstrip()
            if not line or line.lstrip().startswith("#"): continue
            if line[0].isspace():
                if not self.tasks: self.fail("a command without a target")
                self.tasks[-1].commands.append(self.expand(line.strip()))
            elif m := re.match(r"(\w+)\s*=\s*(.*)", line):
                if m.group(1) not in self.given: self.variables[m.group(1)] = self.expand(m.group(2))
            elif ":" in line:
                name, inputs = [p.strip() for p in self.expand(line).split(":", 1)]
                phony = name.startswith("!")
                name = name.lstrip("!")
                if not name: self.fail("a target needs a name")
                if name in seen: self.fail(f"{name} was already defined in line {seen[name]}")
                seen[name] = i
                self.tasks.append(Task(name, inputs.split(), phony=phony, line=i))
            else: self.fail(f"cannot read {line!r}")
        return self.tasks

# `variables` come from the command line and win over those in the file.
def parse(text, path="build.mk", variables: dict[str, str] = {}): return Parser(path, set(variables), variables.copy()).parse(text)

test "parsing":
    tasks = parse("""
# demo
out = café
${out}/a.txt: in.txt
    upper ${out}
!all: ${out}/a.txt
""")
    assert [t.name for t in tasks] == ["café/a.txt", "all"]
    assert tasks[0].inputs == ["in.txt"] and tasks[0].commands == ["upper café"] and tasks[1].phony

test "variables from outside win":
    assert parse("a = 1\nx: ${a} ${b}", "f", {"a": "2", "b": "3"})[0].inputs == ["2", "3"]

test "errors have line numbers":
    for text, want in [("x: y\nx: z", "f:2: x was already defined in line 1"), ("  cmd", "f:1: a command without a target"),
                       ("\n\nwhat", "f:3: cannot read 'what'"), ("a: ${b}", "f:1: unknown variable b"), (": a", "f:1: a target needs a name")]:
        try:
            parse(text, "f")
            assert False, text
        except SyntaxProblem as e: assert str(e) == want
