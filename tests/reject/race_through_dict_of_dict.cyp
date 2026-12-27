# error: spawned code uses the global variable 'ROW'
# the list goes through three containers and a tuple
ROW = [1, 2]
STORE: dict[str, dict[int, tuple[int, list[int]]]] = {}
def work() -> int: return sum(ROW)
def main():
    STORE.setdefault("a", {})[1] = (5, ROW)
    t = spawn work()
    for k, d in STORE.items():
        for i, pair in d.items():
            n, r = pair
            r.append(n)
    print(t.join())
main()
