//! A small bytecode interpreter: a stack machine, a loop over the instructions and a match with one arm for each kind of
//! instruction. The program of main.cyp in safe Rust: an enum for the instructions, a Vec of structs for the program, a Vec as the
//! stack. It runs program.txt (next to this file), which counts the primes below 300000 by trial division and sums them, then
//! sums squares modulo a prime; it prints what the program prints.
use std::fs;

#[derive(Clone, Copy, Debug, PartialEq)]
enum Op {
    Halt,
    Push,
    Load,
    Store,
    Add,
    Sub,
    Mul,
    Mod,
    Lt,
    Le,
    Jmp,
    Jz,
    Print,
}

const NAMES: [(&str, Op); 13] = [
    ("HALT", Op::Halt),
    ("PUSH", Op::Push),
    ("LOAD", Op::Load),
    ("STORE", Op::Store),
    ("ADD", Op::Add),
    ("SUB", Op::Sub),
    ("MUL", Op::Mul),
    ("MOD", Op::Mod),
    ("LT", Op::Lt),
    ("LE", Op::Le),
    ("JMP", Op::Jmp),
    ("JZ", Op::Jz),
    ("PRINT", Op::Print),
];

#[derive(Clone, Copy, Debug)]
struct Instruction {
    op: Op,
    arg: i64,
}

/// One instruction and its argument for each line; ';' starts a comment
fn load(path: &str) -> Result<Vec<Instruction>, String> {
    let text = fs::read_to_string(path).map_err(|e| format!("cannot open {path}: {e}"))?;
    let mut program = Vec::new();
    for line in text.lines() {
        let mut words = line.split(';').next().unwrap_or("").split_whitespace();
        let Some(name) = words.next() else { continue };
        let op = NAMES.iter().find(|(n, _)| *n == name).map(|&(_, op)| op).ok_or(format!("unknown instruction {name}"))?;
        let arg = match words.next() {
            Some(word) => word.parse().map_err(|_| format!("not a number: {word}"))?,
            None => 0,
        };
        program.push(Instruction { op, arg });
    }
    Ok(program)
}

fn pop(stack: &mut Vec<i64>) -> i64 {
    stack.pop().expect("the stack is empty")
}

/// Runs the program until HALT and returns the number of instructions that it executed
fn run(program: &[Instruction]) -> i64 {
    let mut stack: Vec<i64> = Vec::new();
    let mut variables = [0i64; 8];
    let mut pc = 0usize;
    let mut steps = 0i64;
    loop {
        let Instruction { op, arg } = program[pc];
        pc += 1;
        steps += 1;
        match op {
            Op::Push => stack.push(arg),
            Op::Load => stack.push(variables[arg as usize]),
            Op::Store => variables[arg as usize] = pop(&mut stack),
            Op::Add => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(a + b);
            }
            Op::Sub => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(a - b);
            }
            Op::Mul => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(a * b);
            }
            Op::Mod => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(a % b);
            }
            Op::Lt => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(i64::from(a < b));
            }
            Op::Le => {
                let (b, a) = (pop(&mut stack), pop(&mut stack));
                stack.push(i64::from(a <= b));
            }
            Op::Jmp => pc = arg as usize,
            Op::Jz => {
                if pop(&mut stack) == 0 {
                    pc = arg as usize;
                }
            }
            Op::Print => println!("{}", pop(&mut stack)),
            Op::Halt => return steps,
        }
    }
}

fn main() {
    let program = load("program.txt").unwrap_or_else(|e| panic!("{e}"));
    let steps = run(&program);
    println!("{steps} instructions executed");
}
