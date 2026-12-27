# error: spawned code uses the global variable 'TABLE'
# the variable gets a list of TABLE before the exception, and is changed behind it
TABLE = [[1, 2], [3, 4]]
def work(k: int) -> int: return sum(sum(r) for r in TABLE) + k
def main():
    t = spawn work(1)
    row = [0]
    try:
        row = TABLE[0]
        raise ValueError("x")
    except ValueError:
        row.append(3)
    row = [1]
    print(t.join(), row)
main()
