# EXPECTED: prints 0 False True (or, at worst, the error "cannot tell the type of this value yet")
# HAPPENS:  the generated C code does not compile ("too many arguments to function 'fn4'; expected 0, have 1"): the body of
#           S.undo is missing. undo() is called before the element type of self.history is known (push() fixes it later).
#           Without the line 'n = s.n' the compiler reports "cannot tell the type of this value yet" instead.
class S:
    def __init__(self):
        self.n = 0
        self.history = []
    def push(self, x):
        self.history.append((x, 1))
    def undo(self):
        if not self.history:
            return False
        name, n = self.history.pop()
        return True
def main():
    s = S()
    n = s.n
    print(n, s.undo())
    s.push("a")
    print(s.undo())
main()
