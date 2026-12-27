# error: spawned code uses the global variable 'H'
G = [[0]]
class A:
    def get(self) -> list[list[int]]: return [[9]]
class B(A):
    def get(self) -> list[list[int]]: return [G[0]]
X: list[A] = [A(), B()]
H = X[1].get()
def work() -> int: return len(H[0])
def change(): G[0].append(1)
def main():
    t = spawn work()
    change()
    print(t.join())
main()
