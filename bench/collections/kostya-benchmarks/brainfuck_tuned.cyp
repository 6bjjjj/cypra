# operations are structs in a list, cells of 32 bits, the place on the tape is passed on
import os, sys
from notify import notify, notify_with_pid

DEC, INC, PREV, NEXT, PRINT, LOOP = 0, 1, 2, 3, 4, 5
struct Op:
    kind: int
    body: list[Op]                       # of a loop, else empty

NOTHING: list[Op] = []

class Printer:
    quiet: bool
    sum1: int = 0
    sum2: int = 0
    def show(self, n: int):
        if self.quiet:
            self.sum1 = (self.sum1 + n) % 255
            self.sum2 = (self.sum2 + self.sum1) % 255
        else: print(chr(n), end="", flush=True)
    def checksum(self) -> int: return self.sum2 << 8 | self.sum1

def parse(source: Iterator[str]) -> list[Op]:
    ops: list[Op] = []
    for c in source:
        if c == "[": ops.append(Op(LOOP, parse(source)))
        elif c == "]": break
        else:
            kind = "-+<>.".find(c)
            if kind >= 0: ops.append(Op(kind, NOTHING))
    return ops

# Runs the program from place pos of the tape on, and returns the place where it ends.
def run(program: list[Op], tape: list[i32], pos: int, printer: Printer) -> int:
    for op in program:
        if op.kind == LOOP:
            while tape[pos] > 0: pos = run(op.body, tape, pos, printer)
        elif op.kind == INC: tape[pos] += 1
        elif op.kind == DEC: tape[pos] -= 1
        elif op.kind == NEXT:
            pos += 1
            if pos >= len(tape): tape.append(0)
        elif op.kind == PREV: pos -= 1
        else: printer.show(int(tape[pos]))
    return pos

def run_text(text: str, printer: Printer): run(parse(iter(text)), [0], 0, printer)

def verify():
    left, right = Printer(True), Printer(True)
    run_text("++++++++[>++++[>++>+++>+++>+<<<<-]>+>+>->>+[<]<-]>>.>---.+++++++..+++.>>.<-.<.+++.------.--------.>>+.>++.", left)
    for c in "Hello World!\n": right.show(ord(c))
    assert left.checksum() == right.checksum()

def main():
    verify()
    if len(sys.argv) < 2: exit(1)
    with open(sys.argv[1]) as f: text = f.read()
    printer = Printer("QUIET" in os.environ)
    notify_with_pid("Cypra")
    run_text(text, printer)
    notify("stop")
    if printer.quiet: print("Output checksum:", printer.checksum())
