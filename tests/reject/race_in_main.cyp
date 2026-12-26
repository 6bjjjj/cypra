# error: spawned code uses the global variable 'TABLE'
# main() is called by the language itself; what it changes counts for `cypra check` as well
TABLE: list[int] = [7, 9]
def work() -> int: return TABLE[1]
def main():
    t = spawn work()
    TABLE[1] = 3
    print(t.join())
