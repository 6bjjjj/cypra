# error: spawned code uses the global variable 'ROW'
# a method of a struct keeps the list, and the main thread changes it there
struct Holder:
    rows: list[list[int]] = []
    def put(self, r: list[int]): self.rows = [r]
ROW = [1, 2]
H = Holder()
H.put(ROW)
def work() -> int: return sum(ROW)
def main():
    t = spawn work()
    H.rows[0].append(3)
    print(t.join())
main()
