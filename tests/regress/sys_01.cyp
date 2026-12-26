# UNSOUND: a data race the compiler does not see.
# expected: compile error "spawned code calls a function value ... uses the global variable 'log'" (as for a direct call)
# happens:  compiles; threads append to one global list: wrong counts, corrupted memory or a crash.
# cause:    effects.rs check(): for function values the spawned code may call, only summary(v).globals is looked at, not
#           summary(v).fn_calls. A function value that calls another function value hides the global.
log: list[str] = []
def note(): log.append("x" * 10)
def wrap(f: fn() -> None) -> fn(int) -> None: return lambda n: f()
def work(g: fn(int) -> None):
    for i in range(300000): g(i)

ts = [spawn work(wrap(note)) for _ in range(4)]
for t in ts: t.join()
print(len(log), "of", 4 * 300000)
print(sum(len(s) for s in log))
