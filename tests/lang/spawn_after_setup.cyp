# A module sets up its struct before the first task exists: tasks may read it
struct Conf:
    width: int = 10
    height: int = 10
    def resize(self, w: int, h: int):
        self.width = w
        self.height = h
CONF = Conf()
CONF.resize(3, 4)
def row(y: int) -> int: return y * CONF.width
def main():
    t = spawn row(2)
    print(t.join())
main()
