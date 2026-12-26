# indices from both ends, their errors, and remove() at every place of lists of many lengths
def at(xs: list[int], i: int) -> str:
    try: return str(xs[i])
    except IndexError as e: return "IndexError " + e.message
xs = [10, 20, 30]
print([at(xs, i) for i in [0, 2, -1, -3]])
print([at(xs, i) for i in [3, -4, 9223372036854775807, -9223372036854775807]], at([], 0), at([], -1))
bad = 0
for n in range(1, 70):
    for k in range(n):
        a = list(range(100, 100 + n))
        b = [x for x in a if x != 100 + k]
        a.remove(100 + k)
        c = [float(x) for x in range(n)]
        c.remove(float(k))
        if a != b or len(c) != n - 1 or any(c[i] != (i if i < k else i + 1) for i in range(n - 1)): bad += 1
big = list(range(1000))
big.remove(3)
big.remove(998)
print(bad, len(big), big[2:5], big[-2:])
words = ["a", "b", "c", "b"]
words.remove("b")
print(words)
try: words.remove("z")
except ValueError as e: print(e)
