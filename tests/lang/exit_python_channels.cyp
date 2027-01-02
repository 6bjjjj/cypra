# The program ends while two tasks still send to each other through channels of the main program, and Python is in use
import python.math as math
CH = Channel[list[int]](10)
BACK = Channel[list[int]](10)
def one():
    for v in CH: BACK.send([v[0] + 1, 1])
def two():
    CH.send([1, 1])
    for v in BACK: CH.send([v[0] + 1, 1])
a = spawn one()
b = spawn two()
print(math.sqrt(4.0))
