# structs of u16 for the tables, u8 and i8 counters
#
# As sudoku.cyp, with small numbers: the 4 constraints of a choice and the 9 choices of a constraint are structs, so that one test of the
# place is enough for all of them. The output is collected in one buffer.
import sys

struct Cons:                             # the constraints of a choice
    a: u16
    b: u16
    c: u16
    d: u16
struct Choices:                          # the choices of a constraint
    a: u16
    b: u16
    c: u16
    d: u16
    e: u16
    f: u16
    g: u16
    h: u16
    i: u16
struct Tables:
    cons: list[Cons]
    choices: list[Choices]
    flat: list[u16]                      # the same choices one after the other: number k of constraint c is flat[9 * c + k]
struct Best:                             # the constraint with the fewest allowed choices, and their number
    least: u8
    c: u16

def tables() -> Tables:
    cons = [Cons(u16(9 * i + j), u16((i // 3 * 3 + j // 3) * 9 + k + 81), u16(9 * i + k + 162), u16(9 * j + k + 243)) for i in range(9) for j in range(9) for k in range(9)]
    flat: list[u16] = [0] * (324 * 9)
    found = [0] * 324
    for r, q in enumerate(cons):
        for c in (q.a, q.b, q.c, q.d):
            flat[9 * int(c) + found[c]] = u16(r)
            found[c] += 1
    f = flat
    return Tables(cons, [Choices(f[c], f[c + 1], f[c + 2], f[c + 3], f[c + 4], f[c + 5], f[c + 6], f[c + 7], f[c + 8]) for c in range(0, len(f), 9)], flat)

def make(t: Tables, blocked: list[i8], free: list[u8], r: int) -> Best:
    best = Best(10, 0)
    q = t.cons[r]
    for c in (q.a, q.b, q.c, q.d): free[c] |= 128
    for c in (q.a, q.b, q.c, q.d):
        s = t.choices[c]
        for rr in (s.a, s.b, s.c, s.d, s.e, s.f, s.g, s.h, s.i):
            b = blocked[rr]
            blocked[rr] = b + 1
            if b != 0: continue
            p = t.cons[rr]
            for cc in (p.a, p.b, p.c, p.d):
                n = free[cc] - 1
                free[cc] = n
                if n < best.least: best = Best(n, cc)
    return best

def undo(t: Tables, blocked: list[i8], free: list[u8], r: int):
    q = t.cons[r]
    for c in (q.a, q.b, q.c, q.d): free[c] &= 127
    for c in (q.a, q.b, q.c, q.d):
        s = t.choices[c]
        for rr in (s.a, s.b, s.c, s.d, s.e, s.f, s.g, s.h, s.i):
            b = blocked[rr] - 1
            blocked[rr] = b
            if b != 0: continue
            p = t.cons[rr]
            for cc in (p.a, p.b, p.c, p.d): free[cc] += 1

def solve(t: Tables, puzzle: list[u8], out: list[u8]):
    blocked: list[i8] = [0] * 729
    free: list[u8] = [9] * 324
    taken: list[i8] = [-1] * 81
    step: list[i16] = [-1] * 81
    hints = 0
    for i, ch in enumerate(puzzle):
        if ch != ord("."):
            make(t, blocked, free, i * 9 + int(ch) - ord("1"))
            hints += 1
    best = Best(10, 0)
    i = 0
    forward = True
    while True:
        while 0 <= i < 81 - hints:
            if forward:
                if best.least > 1:
                    for c in range(324):
                        if free[c] < best.least:
                            best = Best(free[c], u16(c))
                            if best.least <= 1: break
                step[i] = i16(best.c)
                if best.least == 0 or best.least == 10:
                    taken[i] = -1
                    i -= 1
                    forward = False
                    if i < 0: return
            row = 9 * int(step[i])
            k = int(taken[i])
            if not forward and k >= 0: undo(t, blocked, free, int(t.flat[row + k]))
            k += 1
            while k < 9 and blocked[t.flat[row + k]] != 0: k += 1
            forward = k < 9
            if forward:
                best = make(t, blocked, free, int(t.flat[row + k]))
                taken[i] = i8(k)
                i += 1
            else:
                taken[i] = -1
                i -= 1
        if i < 0: return
        start = len(out)
        out.extend(puzzle)
        for j in range(i):
            r = int(t.flat[9 * int(step[j]) + int(taken[j])])
            out[start + r // 9] = u8(r % 9 + ord("1"))
        out.append(10)
        i -= 1
        forward = False

HARD20 = """
..............3.85..1.2.......5.7.....4...1...9.......5......73..2.1........4...9
.......12........3..23..4....18....5.6..7.8.......9.....85.....9...4.5..47...6...
.2..5.7..4..1....68....3...2....8..3.4..2.5.....6...1...2.9.....9......57.4...9..
........3..1..56...9..4..7......9.5.7.......8.5.4.2....8..2..9...35..1..6........
12.3....435....1....4........54..2..6...7.........8.9...31..5.......9.7.....6...8
1.......2.9.4...5...6...7...5.9.3.......7.......85..4.7.....6...3...9.8...2.....1
.......39.....1..5..3.5.8....8.9...6.7...2...1..4.......9.8..5..2....6..4..7.....
12.3.....4.....3....3.5......42..5......8...9.6...5.7...15..2......9..6......7..8
..3..6.8....1..2......7...4..9..8.6..3..4...1.7.2.....3....5.....5...6..98.....5.
1.......9..67...2..8....4......75.3...5..2....6.3......9....8..6...4...1..25...6.
..9...4...7.3...2.8...6...71..8....6....1..7.....56...3....5..1.4.....9...2...7..
....9..5..1.....3...23..7....45...7.8.....2.......64...9..1.....8..6......54....7
4...3.......6..8..........1....5..9..8....6...7.2........1.27..5.3....4.9........
7.8...3.....2.1...5.........4.....263...8.......1...9..9.6....4....7.5...........
3.7.4...........918........4.....7.....16.......25..........38..9....5...2.6.....
........8..3...4...9..2..6.....79.......612...6.5.2.7...8...5...1.....2.4.5.....3
.......1.4.........2...........5.4.7..8...3....1.9....3..4..2...5.1........8.6...
.......12....35......6...7.7.....3.....4..8..1...........12.....8.....4..5....6..
1.......2.9.4...5...6...7...5.3.4.......6........58.4...2...6...3...9.8.7.......1
.....1.2.3...4.5.....6....7..2.....1.8..9..3.4.....8..5....2....9..3.4....67.....
""".split()

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 200
    t = tables()
    puzzles = [p.encode() for p in HARD20]
    out: list[u8] = []
    for _ in range(n):
        for p in puzzles:
            solve(t, p, out)
            out.append(10)
        if len(out) >= 1 << 16:
            print(out.decode(), end="")
            out.clear()
    print(out.decode(), end="")
