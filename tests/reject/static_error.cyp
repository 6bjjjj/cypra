# error: add() does not work with str
def add(a, b):
    if isinstance(b, str): static_error(f"add() does not work with {type(b)}")
    else: return a + b
print(add(1, 2))
print(add(1, "x"))
