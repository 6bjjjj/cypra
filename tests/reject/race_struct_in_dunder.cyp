# error: spawned code uses the global variable 'CONF'
# showing an object changes it
struct Conf:
    n: int = 0
CONF = Conf()
class Loud:
    def __str__(self) -> str:
        CONF.n += 1
        return "loud"
def work() -> int: return CONF.n
def main():
    t = spawn work()
    print(f"{Loud()}")
    print(t.join())
main()
