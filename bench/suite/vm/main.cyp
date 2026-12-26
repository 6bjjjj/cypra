# A small bytecode interpreter: a stack machine, a loop over the instructions and one branch for each kind of instruction. It runs
# program.txt (next to this file), which counts the primes below 300000 by trial division and sums them, then sums squares modulo a
# prime; every version of the benchmark reads the same program and prints what the program prints.

NAMES = ["HALT", "PUSH", "LOAD", "STORE", "ADD", "SUB", "MUL", "MOD", "LT", "LE", "JMP", "JZ", "PRINT"]
HALT, PUSH, LOAD, STORE, ADD, SUB, MUL, MOD, LT, LE, JMP, JZ, PRINT = range(13)


def load(path: str) -> list[tuple[int, int]]:
    """One (instruction, argument) for each line; ';' starts a comment"""
    program: list[tuple[int, int]] = []
    with open(path) as f:
        for line in f:
            words = line.split(";")[0].split()
            if words:
                program.append((NAMES.index(words[0]), int(words[1]) if len(words) > 1 else 0))
    return program


def run(program: list[tuple[int, int]]) -> int:
    """Runs the program until HALT and returns the number of instructions that it executed"""
    stack: list[int] = []
    variables = [0] * 8
    pc = 0
    steps = 0
    while True:
        op, arg = program[pc]
        pc += 1
        steps += 1
        if op == PUSH:
            stack.append(arg)
        elif op == LOAD:
            stack.append(variables[arg])
        elif op == STORE:
            variables[arg] = stack.pop()
        elif op == ADD:
            b = stack.pop()
            a = stack.pop()
            stack.append(a + b)
        elif op == SUB:
            b = stack.pop()
            a = stack.pop()
            stack.append(a - b)
        elif op == MUL:
            b = stack.pop()
            a = stack.pop()
            stack.append(a * b)
        elif op == MOD:
            b = stack.pop()
            a = stack.pop()
            stack.append(a % b)
        elif op == LT:
            b = stack.pop()
            a = stack.pop()
            stack.append(1 if a < b else 0)
        elif op == LE:
            b = stack.pop()
            a = stack.pop()
            stack.append(1 if a <= b else 0)
        elif op == JMP:
            pc = arg
        elif op == JZ:
            if stack.pop() == 0:
                pc = arg
        elif op == PRINT:
            print(stack.pop())
        elif op == HALT:
            return steps
        else:
            raise ValueError(f"unknown instruction {op}")


def main():
    program = load("program.txt")
    steps = run(program)
    print(steps, "instructions executed")


main()
