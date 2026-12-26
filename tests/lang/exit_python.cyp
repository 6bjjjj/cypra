# What Python code gives to sys.exit() arrives as it would in Python; its text is printed only when nobody catches it.
import python.sys as pysys
import python.builtins as builtins

def show(e: SystemExit): print("caught", repr(e.code), "|", e)
try: pysys.exit(5)
except SystemExit as e: show(e)
try: pysys.exit("not printed")
except SystemExit as e: show(e)
try: pysys.exit()
except SystemExit as e: show(e)
try: pysys.exit(0)
except SystemExit as e: show(e)
try: pysys.exit(True)
except SystemExit as e: show(e)
try: pysys.exit(2.5)
except SystemExit as e: show(e)
try: builtins.exec("raise KeyboardInterrupt")
except KeyboardInterrupt: print("interrupted")

# the other way: what this program gives to exit(), caught by Python code that called one of its functions
names = builtins.dict()
builtins.exec("def caught(f):\n    try: f()\n    except SystemExit as e: return repr(e.code)", names)
def number() -> int: exit(7)
def text() -> int: exit("a text")
def nothing() -> int: exit()
def flag() -> int: exit(False)
def part() -> int: exit(1.5)
print(names["caught"](number), names["caught"](text), names["caught"](nothing), names["caught"](flag), names["caught"](part))
try: pysys.exit(3)
finally: print("end")
