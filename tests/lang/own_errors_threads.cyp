# Exceptions of the program's own in tasks, channels and loops

class Refused(Exception):
    code: int = 3

class Worse(Refused):
    names: list[str] = []

def broken(n: int) -> Refused: return Refused(f"number {n}", n)

def tried(i: int) -> Refused?:
    try:
        if i % 2: raise Refused("odd", i)
    except Refused as x: return x
    return None

def main():
    e = (spawn broken(4)).join()
    print(e, e.code)
    c = Channel[Refused](2)
    c.send(Worse("sent", 5, ["a", "b"]))
    got = c.recv()
    print(got, got.code, isinstance(got, Worse))
    print([x.code if x is not None else -1 for x in parallel [tried(i) for i in range(6)]])
main()
