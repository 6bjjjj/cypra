xs = [10, 20, 30]
i: u64 = 2
print(xs[i], xs[u64(0)])
xs[i] = 5
xs[u64(1)] += 2
print(xs)
big: u64 = 18446744073709551615
try: print(xs[big])
except OverflowError as e: print("OverflowError")
j: u64 = 3
try: print(xs[j])
except IndexError as e: print("IndexError")
