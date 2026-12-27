# error: spawned code uses the global variable 'ROW'
ROW = [1, 2]
def inner() -> int: return sum(ROW)
def outer() -> int:
    t = spawn inner()
    return t.join()
def main():
    t = spawn outer()
    r = ROW
    r.append(1)
    print(t.join())
main()
