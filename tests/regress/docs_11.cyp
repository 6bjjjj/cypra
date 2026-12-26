# EXPECTED: 06.05.2024 (Python)
# ACTUAL:   ValueError: Invalid format specifier '%d.%m.%Y' for object of type 'str' at run time:
#           date, time and datetime in std/datetime.cyp do not define __format__ (which the language now supports)
from datetime import date
print(f"{date(2024, 5, 6):%d.%m.%Y}")
