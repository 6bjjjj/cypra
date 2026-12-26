class BuildError(Exception): pass

class SyntaxProblem(BuildError):
    path: str = ""
    line: int = 0
    def __str__(self): return f"{self.path}:{self.line}: {self.message}"

class CycleError(BuildError):
    cycle: list[str] = []
    def __str__(self): return "circular dependency: " + " -> ".join(self.cycle)

class TaskFailed(BuildError):
    task: str = ""
    output: str = ""
