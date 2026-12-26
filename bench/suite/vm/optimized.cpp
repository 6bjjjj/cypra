// A small bytecode interpreter, tuned by an expert: the same stack machine as main.cyp, executing the same instructions of
// program.txt one by one (the count of executed instructions is printed), single-threaded. What differs is how it is done:
//   * direct threading: the program is translated once into an array of {address of the code of the instruction, argument}, and
//     every instruction ends with a jump to the code of the next one (GCC's labels as values), so there is no central switch and
//     the processor predicts every jump separately;
//   * the top of the stack lives in a register, the rest in a small fixed array; the variables in a fixed array;
//   * no checks: the program is known to be correct (it never empties the stack and never divides by zero).
// It counts the primes below 300000 by trial division and sums them, then sums squares modulo a prime; it prints what the program
// prints.
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <vector>

enum Op { HALT, PUSH, LOAD, STORE, ADD, SUB, MUL, MOD, LT, LE, JMP, JZ, PRINT, COUNT };
static const char* const NAMES[COUNT] = {"HALT", "PUSH", "LOAD", "STORE", "ADD", "SUB", "MUL", "MOD", "LT", "LE", "JMP", "JZ", "PRINT"};

struct Instruction {
    int op;
    int64_t arg;
};

// One instruction and its argument for each line; ';' starts a comment
static std::vector<Instruction> load(const char* path) {
    FILE* f = std::fopen(path, "rb");
    if (!f) { std::fprintf(stderr, "cannot open %s\n", path); std::exit(1); }
    std::vector<Instruction> program;
    char line[256];
    while (std::fgets(line, sizeof line, f)) {
        if (char* comment = std::strchr(line, ';')) *comment = 0;
        char name[32];
        long long arg = 0;
        int got = std::sscanf(line, "%31s %lld", name, &arg);
        if (got < 1) continue;
        int op = 0;
        while (op < COUNT && std::strcmp(NAMES[op], name) != 0) op++;
        if (op == COUNT) { std::fprintf(stderr, "unknown instruction %s\n", name); std::exit(1); }
        program.push_back({op, got == 2 ? arg : 0});
    }
    std::fclose(f);
    return program;
}

struct Threaded {
    const void* code;                                  // where the code of the instruction is
    int64_t arg;                                       // the argument; for jumps the index of the target
};

// Runs the program until HALT and returns the number of instructions that it executed
static int64_t run(const std::vector<Instruction>& program) {
    static const void* const labels[COUNT] = {&&halt, &&push, &&load, &&store, &&add, &&sub, &&mul, &&mod, &&lt, &&le, &&jmp, &&jz, &&print};
    std::vector<Threaded> code(program.size());
    for (size_t i = 0; i < program.size(); i++) code[i] = {labels[program[i].op], program[i].arg};
    const Threaded* const base = code.data();
    const Threaded* ip = base;
    int64_t stack[64];
    int64_t* sp = stack;                               // the free place above the second number
    int64_t tos = 0;                                   // the number on top
    int64_t variables[8] = {};
    int64_t steps = 1;
#define NEXT() do { steps++; goto *(++ip)->code; } while (0)
#define JUMP(to) do { steps++; ip = base + (to); goto *ip->code; } while (0)
    goto *ip->code;
push:  *sp++ = tos; tos = ip->arg; NEXT();
load:  *sp++ = tos; tos = variables[ip->arg]; NEXT();
store: variables[ip->arg] = tos; tos = *--sp; NEXT();
add:   tos = *--sp + tos; NEXT();
sub:   tos = *--sp - tos; NEXT();
mul:   tos = *--sp * tos; NEXT();
mod:   tos = *--sp % tos; NEXT();
lt:    tos = *--sp < tos; NEXT();
le:    tos = *--sp <= tos; NEXT();
jmp:   JUMP(ip->arg);
jz: {
        const int64_t value = tos;
        tos = *--sp;
        if (value == 0) JUMP(ip->arg);
        NEXT();
    }
print: std::printf("%lld\n", static_cast<long long>(tos)); tos = *--sp; NEXT();
halt:  return steps;
#undef NEXT
#undef JUMP
}

int main() {
    std::vector<Instruction> program = load("program.txt");
    int64_t steps = run(program);
    std::printf("%lld instructions executed\n", static_cast<long long>(steps));
}
