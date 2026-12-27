# error: spawned code uses the global variable 'TABLE'
# a list that lies in TABLE changes through another name, after the task has started
TABLE = [[1], [2]]
FIRST = TABLE[0]
def work() -> int: return sum(len(r) for r in TABLE)
def main():
    t = spawn work()
    FIRST.append(3)
    print(t.join())
main()
