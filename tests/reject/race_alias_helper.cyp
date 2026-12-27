# error: spawned code uses the global variable 'H'
G = [[0]]
def pick(rows: list[list[int]]) -> list[int]: return rows[0]
H = [pick(G)]
def work() -> int: return len(H[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
