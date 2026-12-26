// A small bytecode interpreter: a stack machine, a loop over the instructions and a switch with one case for each kind of
// instruction. The program of main.cyp in ordinary modern C++: an enum class for the instructions, a vector of structs for the
// program, std::vector as the stack. It runs program.txt (next to this file), which counts the primes below 300000 by trial
// division and sums them, then sums squares modulo a prime; it prints what the program prints.
#include <algorithm>
#include <cstdint>
#include <fstream>
#include <iostream>
#include <sstream>
#include <stdexcept>
#include <string>
#include <vector>

enum class Op { Halt, Push, Load, Store, Add, Sub, Mul, Mod, Lt, Le, Jmp, Jz, Print };
const std::vector<std::string> NAMES = {"HALT", "PUSH", "LOAD", "STORE", "ADD", "SUB", "MUL", "MOD", "LT", "LE", "JMP", "JZ", "PRINT"};

struct Instruction {
    Op op;
    int64_t arg;
};

// One instruction and its argument for each line; ';' starts a comment
std::vector<Instruction> load(const std::string& path) {
    std::ifstream file(path);
    if (!file) throw std::runtime_error("cannot open " + path);
    std::vector<Instruction> program;
    std::string line;
    while (std::getline(file, line)) {
        std::istringstream words(line.substr(0, line.find(';')));
        std::string name;
        if (!(words >> name)) continue;
        auto found = std::find(NAMES.begin(), NAMES.end(), name);
        if (found == NAMES.end()) throw std::runtime_error("unknown instruction " + name);
        int64_t arg = 0;
        words >> arg;
        program.push_back({static_cast<Op>(found - NAMES.begin()), arg});
    }
    return program;
}

// Runs the program until HALT and returns the number of instructions that it executed
int64_t run(const std::vector<Instruction>& program) {
    std::vector<int64_t> stack;
    std::vector<int64_t> variables(8, 0);
    auto pop = [&stack] {
        int64_t value = stack.back();
        stack.pop_back();
        return value;
    };
    size_t pc = 0;
    int64_t steps = 0;
    while (true) {
        const Instruction& instruction = program[pc];
        pc++;
        steps++;
        switch (instruction.op) {
        case Op::Push: stack.push_back(instruction.arg); break;
        case Op::Load: stack.push_back(variables[instruction.arg]); break;
        case Op::Store: variables[instruction.arg] = pop(); break;
        case Op::Add: {
            int64_t b = pop(), a = pop();
            stack.push_back(a + b);
            break;
        }
        case Op::Sub: {
            int64_t b = pop(), a = pop();
            stack.push_back(a - b);
            break;
        }
        case Op::Mul: {
            int64_t b = pop(), a = pop();
            stack.push_back(a * b);
            break;
        }
        case Op::Mod: {
            int64_t b = pop(), a = pop();
            stack.push_back(a % b);
            break;
        }
        case Op::Lt: {
            int64_t b = pop(), a = pop();
            stack.push_back(a < b ? 1 : 0);
            break;
        }
        case Op::Le: {
            int64_t b = pop(), a = pop();
            stack.push_back(a <= b ? 1 : 0);
            break;
        }
        case Op::Jmp: pc = static_cast<size_t>(instruction.arg); break;
        case Op::Jz:
            if (pop() == 0) pc = static_cast<size_t>(instruction.arg);
            break;
        case Op::Print: std::cout << pop() << '\n'; break;
        case Op::Halt: return steps;
        default: throw std::runtime_error("unknown instruction");
        }
    }
}

int main() {
    std::vector<Instruction> program = load("program.txt");
    int64_t steps = run(program);
    std::cout << steps << " instructions executed\n";
}
