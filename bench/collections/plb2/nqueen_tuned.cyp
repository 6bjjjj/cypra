# a struct of 16 bytes per row, u32 masks
import sys

struct Row:
    col: i32                             # the column chosen in this row
    l: u32                               # the columns that the queens above attack: along left diagonals, columns, right diagonals
    c: u32
    r: u32

def nq_solve(n: int) -> int:
    rows = [Row(-1, 0, 0, 0)] * n
    all = (u32(1) << n) - 1
    m = 0
    k = 0
    while k >= 0:
        q = rows[k]
        y = (q.l | q.c | q.r) & all
        i = q.col + 1
        if (y ^ all) >> i != 0:          # a column behind the last one that was tried is free
            while i < n and y >> i & 1 != 0: i += 1
            if k < n - 1:
                z = u32(1) << i
                rows[k].col = i
                k += 1
                rows[k].l = (q.l | z) << 1
                rows[k].c = q.c | z
                rows[k].r = (q.r | z) >> 1
            else:
                m += 1                   # a solution
                k -= 1
        else:
            rows[k].col = -1             # nothing left to try: back to the row above
            k -= 1
    return m

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 15
    print(nq_solve(n))
