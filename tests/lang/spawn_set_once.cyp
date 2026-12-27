# set once, in a function that runs before the tasks
struct Conf:
    n: int = 0
    def set_to(self, n: int): self.n = n
CONF = Conf()
def setup(): CONF.set_to(7)
def work() -> int: return CONF.n
def main():
    setup()
    CONF.n += 1
    t = spawn work()
    print(t.join())
main()
