# error: spawned code uses the global variable 'H'
G = {"a": [0]}
H = {k: v for k, v in G.items()}
def work() -> int: return len(H["a"])
def change(): G["a"].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
