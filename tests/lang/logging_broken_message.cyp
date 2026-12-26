# A log call whose values do not fit its message is told on stderr; the program goes on, and the messages after it are right
import logging, sys
logging.basicConfig(format="%(levelname)s %(message)s", stream=sys.stdout)
logging.warning("too many", 1)
logging.warning("%s and %s", "one")
logging.error("%d", "text")
logging.warning("fine %s", 3)
print("the program goes on")
logging.error("%(a)s and %%", {"a": 1})
logging.error("50% of it")
logging.error("%5.1f|%-4s|%04d|%x|%r", 2.25, "ab", 7, 255, "q")
logging.critical("%s %s", True, None)
logging.info("%d", "not looked at")
