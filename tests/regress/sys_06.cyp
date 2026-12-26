# BAD MESSAGE: the hint tells the user to do what he did.
# expected: "a str cannot be stored from a parallel loop, use: out = parallel [name(i) for i in range(5)]"
# happens:  "data race: changing an object that other threads can see ... hint: write results to 'out[i]' at the loop index"
def name(i: int) -> str: return f"n{i}"
out = [""] * 5
parallel for i in range(5): out[i] = name(i)
print(out)
