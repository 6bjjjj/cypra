# Small natural changes to a matrix product: whichever way the compiler takes, the numbers are those of the loops. The functions are called through a list, so that it knows nothing about
# their arguments.


def cell(a: list[list[float]], b: list[list[float]], i: int, j: int, n: int) -> float:
    s = 0.0
    for k in range(n): s += a[i][k] * b[k][j]
    return s

def plain(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0.0

def factor(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[i][j] = s
    return 0.0

def counter_returned(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    count = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                s += a[i][k] * b[k][j]
                count += 1
            c[i][j] = s
    return float(count)

def counter_per_element(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    count = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
            count += 1
    return float(count)

def counter_under_condition(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    count = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            if s > 2.0: count += 1
            c[i][j] = s
    return float(count)

def largest(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    most = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
            most = max(most, int(s))
    return float(most)

def minus(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] - b[k][j]
            c[i][j] = s
    return 0.0

def square_of_difference(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                d = a[i][k] - b[k][j]
                s += d * d
            c[i][j] = s
    return 0.0

def smallest_sum(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 1e9
            for k in range(n): s = min(s, a[i][k] + b[k][j])
            c[i][j] = s
    return 0.0

def condition_inside(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                if a[i][k] > 0.5: s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0.0

def skip_zero(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                x = a[i][k]
                if x == 0.0: continue
                s += x * b[k][j]
            c[i][j] = s
    return 0.0

def add_to_old(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] += s
    return 0.0

def in_place(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            for k in range(n): c[i][j] += a[i][k] * b[k][j]
    return 0.0

def row_names(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        row, out = a[i], c[i]
        for j in range(n):
            s = 0.0
            for k in range(n): s += row[k] * b[k][j]
            out[j] = s
    return 0.0

def enumerate_row(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        row = a[i]
        for j in range(n):
            s = 0.0
            for k, x in enumerate(row): s += x * b[k][j]
            c[i][j] = s
    return 0.0

def zip_rows(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for x, r in zip(a[i], b): s += x * r[j]
            c[i][j] = s
    return 0.0

def sum_generator(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            c[i][j] = sum(a[i][k] * b[k][j] for k in range(n))
    return 0.0

def while_loop(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s, k = 0.0, 0
            while k < n:
                s += a[i][k] * b[k][j]
                k += 1
            c[i][j] = s
    return 0.0

def two_sums(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s, t = 0.0, 0.0
            for k in range(n):
                s += a[i][k] * b[k][j]
                t += b[k][j]
            c[i][j] = s + t
    return 0.0

def divided(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s / (a[i][j] + 3.0)
    return 0.0

def function(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        for j in range(n):
            c[i][j] = cell(a, b, i, j, n)
    return 0.0

def downward(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n - 1, -1, -1):
        for j in range(n - 1, -1, -1):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0.0

def other_order(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for j in range(n):
        for i in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0.0

def part(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(1, n - 1):
        for j in range(2, n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return 0.0

def row_list(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    for i in range(n):
        line: list[float] = []
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            line.append(s)
        c[i] = line
    return 0.0

def after_sum(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    total = 0.0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
            total += s
    return total

def print_free_text(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    label = 'x'
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
    return float(len(label))

n = 37
a = [[(i * j % 17) / 7 for j in range(n)] for i in range(n)]
b = [[(i + 2 * j) % 13 / 3 for j in range(n)] for i in range(n)]
fs = [plain, factor, counter_returned, counter_per_element, counter_under_condition, largest, minus, square_of_difference, smallest_sum, condition_inside, skip_zero, add_to_old, in_place, row_names, enumerate_row, zip_rows, sum_generator, while_loop, two_sums, divided, function, downward, other_order, part, row_list, after_sum, print_free_text]
c = [[1.0] * n for _ in range(n)]
r = fs[0](a, b, c, n)
print('plain', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[1](a, b, c, n)
print('factor', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[2](a, b, c, n)
print('counter_returned', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[3](a, b, c, n)
print('counter_per_element', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[4](a, b, c, n)
print('counter_under_condition', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[5](a, b, c, n)
print('largest', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[6](a, b, c, n)
print('minus', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[7](a, b, c, n)
print('square_of_difference', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[8](a, b, c, n)
print('smallest_sum', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[9](a, b, c, n)
print('condition_inside', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[10](a, b, c, n)
print('skip_zero', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[11](a, b, c, n)
print('add_to_old', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[12](a, b, c, n)
print('in_place', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[13](a, b, c, n)
print('row_names', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[14](a, b, c, n)
print('enumerate_row', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[15](a, b, c, n)
print('zip_rows', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[16](a, b, c, n)
print('sum_generator', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[17](a, b, c, n)
print('while_loop', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[18](a, b, c, n)
print('two_sums', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[19](a, b, c, n)
print('divided', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[20](a, b, c, n)
print('function', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[21](a, b, c, n)
print('downward', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[22](a, b, c, n)
print('other_order', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[23](a, b, c, n)
print('part', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[24](a, b, c, n)
print('row_list', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[25](a, b, c, n)
print('after_sum', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
c = [[1.0] * n for _ in range(n)]
r = fs[26](a, b, c, n)
print('print_free_text', repr(r), repr(sum(sum(x) for x in c)), repr(c[1][3]), repr(c[n - 2][n - 1]))
