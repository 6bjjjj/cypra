# error: spawned code uses the global variable 'H'
G = [0]
H = G
def work() -> int: return len(H)
def change(): G.append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
