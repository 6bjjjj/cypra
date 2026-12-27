# error: spawned code uses the global variable 'CONF'
struct Conf:
    rows: list[int] = [1, 2]
CONF = Conf()
def work() -> int: return len(CONF.rows)
def main():
    t = spawn work()
    del CONF.rows[0]
    print(t.join())
main()
