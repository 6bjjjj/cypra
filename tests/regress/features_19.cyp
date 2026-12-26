# EXPECTED: compile error
# ACTUAL:   compiles; lost updates: __repr__, __eq__ and __hash__ called by str(), ==, dict lookup are not analysed
class C:
    log: list[int] = []
    def __repr__(self) -> str:
        self.log.append(1)
        return "c"
    def __eq__(self, o: C) -> bool:
        self.log.append(1)
        return True
    def __hash__(self) -> int:
        self.log.append(1)
        return 1
def main():
    c = C()
    cs = [c]
    d = {c: 1}
    c.log.clear()
    parallel for i in range(300000):
        s = str(cs)
    print(len(c.log), "expected 300000")
    c.log.clear()
    parallel for i in range(300000):
        s = d[c]
        t = cs == [c]
    print(len(c.log), "expected", 300000 * 2)
main()
