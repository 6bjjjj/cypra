# error: spawned code uses the global variable 'ROW'
# one helper stores a list into an object, another one takes it out and changes it
class Box:
    def __init__(self): self.rows: list[list[int]] = []
    def put(self, r: list[int]): self.rows.append(r)
    def last(self) -> list[int]: return self.rows[-1]
ROW = [1, 2]
def work() -> int: return sum(ROW)
def store(b: Box, r: list[int]): b.put(r)
def grow(b: Box): b.last().append(3)
def main():
    b = Box()
    store(b, ROW)
    t = spawn work()
    grow(b)
    print(t.join())
main()
