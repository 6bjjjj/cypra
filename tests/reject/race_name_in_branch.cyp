# error: spawned code uses the global variable 'TABLE'
# in one of the branches the variable gets a list of TABLE
TABLE = [[1, 2], [3, 4]]
def work(k: int) -> int: return sum(sum(r) for r in TABLE) + k
def main(n: int):
    t = spawn work(1)
    row = [0]
    row = [n]
    if n > 0: row = TABLE[0]
    row.append(3)
    print(t.join())
main(1)
