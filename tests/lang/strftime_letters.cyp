# Every letter of strftime with flags and widths. The .out file is what CPython prints on Linux; here it is the same on every system, but for the zone.
import os, time
from datetime import datetime, date
# A struct_time that knows no zone: Linux writes nothing for %z and %Z, Windows its own zone, whose name depends on the computer
def offset() -> str:
    east = -time.timezone // 60
    sign = "-" if east < 0 else "+"
    return f"{sign}{abs(east) // 60:02}{abs(east) % 60:02}"
def zone(d: datetime) -> str:
    s = time.strftime("%z%Z.", d.timetuple())
    if os.name != "nt": return s
    if time.daylight == 0: return "." if s in [offset() + n + "." for n in time.tzname] else s
    return "." if s[5:-1] in time.tzname else s
# Windows gives its own offset for a time in UTC, too, as CPython does there
def utc(t: time.struct_time) -> str:
    s = time.strftime("%z", t)
    return "+0000" if os.name == "nt" and s == offset() else s
LETTERS = "aAbBcCdDeFgGhHIjklmMnpPrRStTuUVwWxXyYQN%"
for d in [datetime(2024, 1, 6, 5, 7, 9, 1234), datetime(1999, 12, 31, 23, 59, 58), datetime(2005, 1, 2, 12, 0, 0), datetime(2008, 12, 29, 0, 30)]:
    for flags in ["", "-", "_", "0", "^", "5", "05", "_5", "-5", "E", "O", "^12", "--", "_-", "-_"]:
        print(repr(flags), "|".join([d.strftime("%" + flags + c) for c in LETTERS]).replace("\n", "N").replace("\t", "T"))
    print("|".join([d.strftime(f) for f in ["%", "a%", "%%%", "% d", "%-", "%5", "%:", "%:z", "%::z", "é%é", "%10Q", "%E", "%f", "%5f", "%-f", "%z%Z.", "%H:%M:%S.%f", "%#a %#b", "%012F", "%Y%m%d", "it's %-I %p", "%G-W%V-%u", "%g"]]))
    print(d.date().strftime("%H %-d. %B %y"), f"{d:%d/%m/%Y %-H}", d.time().strftime("%H-%-M"), time.strftime("%j %a %-d %f", d.timetuple()), zone(d))
print(time.strftime("%Y-%m-%d %H:%M:%S", time.gmtime(86400)), utc(time.gmtime(86400)), time.asctime(time.gmtime(0)))
