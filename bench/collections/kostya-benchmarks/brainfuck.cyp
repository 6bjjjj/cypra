# an enum with the list of its body, classes Tape and Printer
#
# The program becomes a tree of operations, in which every loop holds its body, and this tree is walked, with a call for each round of a loop.
import os, sys
from notify import notify, notify_with_pid

enum Op:
    Dec
    Inc
    Prev
    Next
    Print
    Loop(body: list[Op])

class Tape:
    pos: int = 0
    cells: list[int] = [0]
    def current(self) -> int: return self.cells[self.pos]
    def inc(self, x: int): self.cells[self.pos] += x
    def prev(self): self.pos -= 1
    def next(self):
        self.pos += 1
        if self.pos >= len(self.cells): self.cells.append(0)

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

# The operations up to the end of the text or of the loop
def parse(source: Iterator[str]) -> list[Op]:
    ops: list[Op] = []
    for c in source:
        match c:
            case "-": ops.append(Op.Dec)
            case "+": ops.append(Op.Inc)
            case "<": ops.append(Op.Prev)
            case ">": ops.append(Op.Next)
            case ".": ops.append(Op.Print)
            case "[": ops.append(Op.Loop(parse(source)))
            case "]": break
            case _: pass
    return ops

def run(program: list[Op], tape: Tape, printer: Printer):
    for op in program:
        match op:
            case Dec: tape.inc(-1)
            case Inc: tape.inc(1)
            case Prev: tape.prev()
            case Next: tape.next()
            case Print: printer.show(tape.current())
            case Loop(body):
                while tape.current() > 0: run(body, tape, printer)

def run_text(text: str, printer: Printer): run(parse(iter(text)), Tape(), printer)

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
