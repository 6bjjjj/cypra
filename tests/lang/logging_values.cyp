# A log message takes every value that % takes: numbers that may be None or come out of JSON, u64, an empty dict. When the text of a value cannot be made, whatever is raised,
# that is told on stderr and the program goes on.
import json, logging, sys
logging.basicConfig(format="%(levelname)s %(message)s", stream=sys.stdout, level=logging.INFO)
sizes = {"a": 5}
parts = {"x": 2.5}
data = json.loads('{"n": 7, "d": {"k": 1}, "e": {}}')
logging.info("size %d", sizes.get("a"))
logging.info("n %d", data["n"])
logging.info("f %5.1f", parts.get("x"))
logging.info("p %.3d", 5)
logging.info("two %d %s", sizes.get("a"), sizes.get("b"))
logging.info("headers: %s", {})
empty: dict[str, int] = {}
logging.info("var: %s", empty)
logging.info("by name %(k)s", {"k": 1})
logging.info("by name %(k)s", {"k": 1, "m": "x"})
logging.info("json %(k)s", data["d"])
logging.info("json %s", data["e"])
logging.info("key %s %d", u64(5), u64(6))
logging.info("large %s", u64(18446744073709551615))
class Broken:
    def __str__(self) -> str: raise RuntimeError("no text")
logging.info("eta %d s", float("inf"))
logging.info("broken %s", Broken())
print("end")
