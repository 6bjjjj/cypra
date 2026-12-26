# BAD MESSAGE: an exception raised inside the standard library shows only the library line; the user's line is nowhere.
# expected (Python): the traceback contains bug_43.cyp line 9. Without --debug at least: "called from bug_43.cyp:9", or a hint to use --debug
# actual: std/math.cyp:44:9:  raise ValueError("math domain error: ...")
# (os.listdir("no_dir") is worse: "FileNotFoundError: ..." without any position)
import math
def area(x: float) -> float:
    y = x - 1.0

    return math.log(y)
print(area(0.0))
