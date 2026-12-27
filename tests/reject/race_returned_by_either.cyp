# error: spawned code uses the global variable 'A'
# the function gives back one of its two arguments
A = [1, 2]
def pick(a: list[int], b: list[int], left: bool) -> list[int]: return a if left else b
def work() -> int: return sum(A)
def main():
    x = pick([0], A, False)
    t = spawn work()
    x.append(3)
    print(t.join())
main()
