import logging
import sys
from logging import Formatter, ListHandler, LogRecord

extern def cys_tempdir() -> str
extern def cys_pid() -> int
extern def cys_remove(path: str)
extern def cys_exists(path: str) -> bool

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"
def read(p: str) -> str:
    with open(p) as f: return f.read()

test "levels and hierarchy":
    root = logging.getLogger()
    h = ListHandler()
    h.setFormatter(Formatter(logging.BASIC_FORMAT))
    root.addHandler(h)
    root.addHandler(h)
    a, ab = logging.getLogger("a"), logging.getLogger("a.b")
    assert logging.getLogger("a.b") is ab and a.getChild("b") is ab and ab.parent is a
    ab.info("no")
    ab.warning("one")
    a.setLevel("DEBUG")
    ab.debug(2)
    ab.setLevel(logging.ERROR)
    ab.warning("no")
    ab.exception("bad", ValueError("v"))
    logging.warning([3])
    logging.info("no")
    assert h.messages == ["WARNING:a.b:one", "DEBUG:a.b:2", "ERROR:a.b:bad\nValueError: v", "WARNING:root:[3]"], str(h.messages)
    own = ListHandler()
    own.setLevel(logging.CRITICAL)
    ab.addHandler(own)
    ab.propagate = False
    ab.critical("c")
    ab.error("e")
    assert own.messages == ["c"] and len(h.messages) == 4 and ab.hasHandlers()
    ab.disabled = True
    ab.critical("d")
    assert len(own.messages) == 1 and not ab.isEnabledFor(50) and repr(a) == "<Logger a (DEBUG)>"
    root.removeHandler(h)
    assert not root.hasHandlers() and logging.getLevelName(30) == "WARNING" and logging.getLevelName(35) == "Level 35"
    assert fails(lambda: a.setLevel("LOUD")) == "ValueError: Unknown level: 'LOUD'"

test "format":
    r = LogRecord("nm", 20, "hi", 1.7e9 + 0.25)
    assert Formatter("[%(levelname)-8s|%(name)5s] %(message)s 100%% %(levelno)d").format(r) == "[INFO    |   nm] hi 100% 20"
    assert Formatter("%(created).2f %(msecs)05d").format(r) == "1700000000.25 00250" and Formatter("%(asctime)s", "%Y").format(r) == "2023"
    t = Formatter("%(asctime)s").format(r)
    assert len(t) == 23 and t.endswith(",250") and t.startswith("2023-11-1")
    assert fails(lambda: print(Formatter("%(nope)s"))).startswith("ValueError") and fails(lambda: print(Formatter("50% x"))).startswith("ValueError")

test "values for the message":
    log = logging.Logger("v", logging.INFO)
    h = ListHandler()
    log.addHandler(h)
    log.info("%s has %d items, %5.1f%% done", "Zoë", 3, 12.345)
    log.info("100% done")
    log.warning("%-5s|%5s|%05d|%+d|%x|%.1s", "ab", "cd", -42, 7, 255, "qq")
    log.error("%s %s %s", [1, 2], {"a": 1}, True)
    log.debug("%d", "never made")
    log.log(logging.CRITICAL, "50%% of %s", 2)
    assert h.messages == ["Zoë has 3 items,  12.3% done", "100% done", "ab   |   cd|-0042|+7|ff|q", "[1, 2] {'a': 1} True", "50% of 2"], str(h.messages)
    # values that do not fit are told on stderr, and nothing arrives at the handlers
    log.info("no place", 1)
    log.info("%d", "x")
    assert len(h.messages) == 5

test "streams and handlers":
    a = ListHandler()
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s", handlers=[a], force=True)
    logging.info("x=%d", 5)
    logging.basicConfig(level=logging.INFO, stream=sys.stdout, format="  %(message)s", force=True)
    logging.info("on standard output")
    assert a.messages == ["INFO x=5"] and logging.StreamHandler("stdout").stream == "stdout" and logging.StreamHandler().stream == "stderr"
    logging.getLogger().handlers = []

test "files":
    p = f"{cys_tempdir()}/cypra_log_{cys_pid()}.log"
    logging.basicConfig(level="INFO", format="%(levelname)s %(message)s", filename=p, filemode="w", force=True)
    logging.info("first")
    logging.debug("no")
    logging.getLogger("x").error("é")
    assert read(p) == "INFO first\nERROR é\n"
    logging.basicConfig(level="DEBUG")          # already configured: no effect
    logging.debug("no")
    assert read(p) == "INFO first\nERROR é\n"
    logging.shutdown()
    logging.getLogger().handlers = []
    log = logging.Logger("rot")
    log.addHandler(logging.RotatingFileHandler(p, maxBytes=30, backupCount=2))
    for i in range(12): log.warning(f"message {i:02d}")
    logging.getLogger("y").addHandler(log.handlers[0])
    logging.shutdown()
    assert read(p) == "message 10\nmessage 11\n" and read(p + ".1") == "message 08\nmessage 09\n" and read(p + ".2") == "message 06\nmessage 07\n" and not cys_exists(p + ".3")
    for e in ["", ".1", ".2"]: cys_remove(p + e)

def work(log: logging.Logger, n: int) -> int:
    for i in range(n): log.debug(i)
    return sum(len(h.level * "" + "x") for h in log.handlers)
test "in a spawned thread":
    log = logging.Logger("t", logging.INFO)
    log.addHandler(logging.StreamHandler())
    assert (spawn work(log, 10)).join() == 1
