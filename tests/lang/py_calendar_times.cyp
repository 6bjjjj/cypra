# The text of an error of calendar is there everywhere, tm_gmtoff can be calculated with, strptime() keeps the name of the zone, struct_time takes 9 to 11 numbers
import calendar, time, traceback
from datetime import timedelta, timezone
for f in [lambda: str(calendar.monthrange(2024, 13)), lambda: calendar.month(2024, 0)]:
    try: f()
    except calendar.IllegalMonthError as e: print(repr(e), "|", e, "|", traceback.format_exc().strip().split("\n")[-1].split(".")[-1])
try: calendar.setfirstweekday(9)
except ValueError as e: print(repr(e), "|", e, "|", traceback.format_exc().strip().split("\n")[-1].split(".")[-1])
print(timedelta(seconds=time.gmtime(0).tm_gmtoff), timezone(timedelta(seconds=time.gmtime(0).tm_gmtoff)))
def hours(s: int) -> int: return s // 3600
print(hours(time.localtime(0).tm_gmtoff) in range(-12, 15))
t = time.strptime("2024-01-02 03:04:05 UTC", "%Y-%m-%d %H:%M:%S %Z")
print(t.tm_zone, t.tm_isdst, t[:6])
t = time.strptime("2024-01-02 +0200", "%Y-%m-%d %z")
print(t.tm_zone, t.tm_gmtoff)
t = time.struct_time((2024, 1, 31, 12, 0, 0, 2, 31, 0, "UTC", 0))
print(t.tm_zone, t.tm_gmtoff, t.tm_year, len(t))
print(time.struct_time((2024, 1, 31, 12, 0, 0, 2, 31, 0, "CET")).tm_zone, time.struct_time((2024, 1, 31, 12, 0, 0, 2, 31, 0)).tm_zone)
try: print(time.struct_time((2024, 1, 31)))
except TypeError as e: print("TypeError", e)
try: print(time.struct_time((2024, 1, 31, 12, 0, 0, 2, 31, 0, "UTC", 0, 1)))
except TypeError as e: print("TypeError", e)
