TABLE = [[3, 2], [1, 4]]
VIEW: list[list[int]] = []
def work(k: int) -> int: return sum(r[0] for r in TABLE) + k
def main():
    t = spawn work(1)
    VIEW.extend(sorted(TABLE))
    VIEW.reverse()
    print(t.join(), VIEW)
main()
