# A KeyError in a program that never writes that name: it comes from the runtime, and has a __repr__ of its own
def t(f) -> None:
    try: f()
    except Exception as e: print(type(e).__name__, "|", e, "|", repr(e), "|", [e], "|", f"{e!r:>20}")
t(lambda: {1: 2}[5])
t(lambda: {"a": 2}["b"])
t(lambda: {1}.remove(3))
t(lambda: {(1, "x"): 2}[(2, "y")])
t(lambda: ({1} - {1}).pop())
