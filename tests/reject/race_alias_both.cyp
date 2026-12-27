# error: spawned code uses the global variable 'H'
def pair():
    r = [0]
    return ([r], [r])
G, H = pair()
def work() -> int: return len(H[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
