# A text stored into a struct inside of a tuple outlives the round of the loop that made it, although the round gives back what else it made.
struct S:
    name: str
def work(pairs: list[(S, int)]) -> int:
    total = 0
    for i in range(3000):
        if i > 0 and pairs[(i - 1) % 3][0].name != f"name number {i - 1} of many": return -i
        junk = [f"{i} {k} temporary text that is rather long, to be thrown away".upper() for k in range(100)]
        total += len("".join(junk))
        pairs[i % 3][0].name = f"name number {i} of many"
    return total
def main():
    pairs = [(S("a"), 0), (S("b"), 1), (S("c"), 2)]
    n = work(pairs)
    print(n, [p[0].name for p in pairs])
