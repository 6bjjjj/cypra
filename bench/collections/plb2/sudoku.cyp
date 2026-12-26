# lists of int, a function per step
#
# Solves 20 hard sudokus 200 times with the kudoku algorithm and prints every solution.
#
# A sudoku has 729 choices (9 numbers for each of 81 cells) and 324 constraints: a cell holds one number, and each number appears once per
# box, row and column. To solve it means to pick choices that meet every constraint exactly once. Every choice belongs to 4 constraints and
# every constraint has 9 choices. The search counts for every constraint how many of its choices are still allowed, and goes on with the one
# that has the fewest.
import sys

type Table = list[list[int]]

# The constraints of every choice, and the choices of every constraint
def tables() -> (Table, Table):
    cons: Table = []
    for i in range(9):
        for j in range(9):
            for k in range(9):
                cons.append([9 * i + j, (i // 3 * 3 + j // 3) * 9 + k + 81, 9 * i + k + 162, 9 * j + k + 243])
    choices: Table = [[] for _ in range(324)]
    for r, cs in enumerate(cons):
        for c in cs: choices[c].append(r)
    return cons, choices

# Makes choice r: uses up its constraints and forbids the other choices in them. blocked[r] counts the choices made that forbid r, and
# free[c] the allowed choices of constraint c, plus 128 when it is used up. Returns the smallest count among the constraints that changed
# (10: none did), and that constraint.
def make(cons: Table, choices: Table, blocked: list[int], free: list[int], r: int) -> (int, int):
    least, least_c = 10, 0
    for c in cons[r]: free[c] |= 128
    for c in cons[r]:
        for rr in choices[c]:
            blocked[rr] += 1
            if blocked[rr] > 1: continue
            for cc in cons[rr]:
                free[cc] -= 1
                if free[cc] < least: least, least_c = free[cc], cc
    return least, least_c

# Takes choice r back.
def undo(cons: Table, choices: Table, blocked: list[int], free: list[int], r: int):
    for c in cons[r]: free[c] &= 127
    for c in cons[r]:
        for rr in choices[c]:
            blocked[rr] -= 1
            if blocked[rr] > 0: continue
            for cc in cons[rr]: free[cc] += 1

# Prints every solution of a puzzle of 81 characters, "." for an empty cell.
def solve(cons: Table, choices: Table, puzzle: str):
    blocked = [0] * 729
    free = [9] * 324
    taken = [-1] * 81                    # the choice made in each step, one of the 9 of the constraint of the step
    step = [-1] * 81
    hints = 0
    for i, ch in enumerate(puzzle):
        if ch != ".":
            make(cons, choices, blocked, free, i * 9 + int(ch) - 1)
            hints += 1
    least, least_c = 10, 0
    i = 0
    forward = True
    while True:
        while 0 <= i < 81 - hints:
            if forward:
                step[i] = least_c
                if least > 1:
                    for c, n in enumerate(free):
                        if n < least:
                            least, step[i] = n, c
                            if n <= 1: break
                if least == 0 or least == 10:
                    taken[i] = -1
                    i -= 1
                    forward = False
            if i < 0: break
            rs = choices[step[i]]
            if not forward and taken[i] >= 0: undo(cons, choices, blocked, free, rs[taken[i]])
            k = taken[i] + 1
            while k < 9 and blocked[rs[k]] != 0: k += 1
            forward = k < 9
            if forward:
                least, least_c = make(cons, choices, blocked, free, rs[k])
                taken[i] = k
                i += 1
            else:
                taken[i] = -1
                i -= 1
        if i < 0: return
        grid = list(puzzle)
        for j in range(i):
            r = choices[step[j]][taken[j]]
            grid[r // 9] = str(r % 9 + 1)
        print("".join(grid))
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
    cons, choices = tables()
    for _ in range(n):
        for puzzle in HARD20:
            solve(cons, choices, puzzle)
            print()
