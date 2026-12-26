# error: 'Color' has no 'PINK'
from enum import Enum
class Color(Enum):
    RED = 1
print(Color.PINK)
