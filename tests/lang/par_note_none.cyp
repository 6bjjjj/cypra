# ordinary loops say nothing: a sum, results in a new list, a nested loop, lists that hold the numbers of rows, a loop with few rounds
def twice(x: int) -> int: return x * 2
xs = [i for i in range(1000)]
out = [0] * 1000
parallel for i in range(1000): out[i] = twice(xs[i])
total = 0
parallel for x in xs: total += x
ys = parallel [twice(x) for x in xs]
rows = [[float(r * c) for c in range(8)] for r in range(8)]
sums = [0.0] * 8
parallel for r in range(8): sums[r] = sum(rows[r])
own = [0] * 8
parallel for r in range(8): own[r] = rows[r].index(max(rows[r]))
parallel for i in range(1): out[i] = 7
print(sum(out), total, sum(ys), sum(sums), own)
