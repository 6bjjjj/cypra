# lists of int
#
# The number of solutions of the n-queens problem, by backtracking over bit masks.
import sys

def nq_solve(n: int) -> int:
    a = [-1] * n                         # the column chosen in each row
    l, c, r = [0] * n, [0] * n, [0] * n  # for each row, the columns that the queens above attack: along left diagonals, columns, right diagonals
    all = (1 << n) - 1
    m = 0
    k = 0
    while k >= 0:
        y = (l[k] | c[k] | r[k]) & all
        if (y ^ all) >> (a[k] + 1) != 0:     # a column behind the last one that was tried is free
            i = a[k] + 1
            while i < n and y & 1 << i != 0: i += 1
            if k < n - 1:
                z = 1 << i
                a[k] = i
                k += 1
                l[k] = (l[k - 1] | z) << 1
                c[k] = c[k - 1] | z
                r[k] = (r[k - 1] | z) >> 1
            else:
                m += 1                   # a solution
                k -= 1
        else:
            a[k] = -1                    # nothing left to try: back to the row above
            k -= 1
    return m

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 15
    print(nq_solve(n))
