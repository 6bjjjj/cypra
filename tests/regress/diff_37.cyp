# expected (Python): 5.729577951308233 465428353255261088
# actual: 5.729577951308232, then OverflowError in std/math.cyp:85
# math.degrees must be x * (180 / pi) (radians: x * (pi / 180)); math.comb overflows in an intermediate product although the result fits
import math
print(math.degrees(0.1))
print(math.comb(62, 31))
