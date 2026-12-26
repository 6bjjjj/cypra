# Calendars as numbers and text, like Python's calendar.
#
#     import calendar
#     print(calendar.isleap(2024), calendar.monthrange(2024, 2), calendar.month_name[2])
#     print(calendar.month(2024, 2));  calendar.prcal(2024)
#     for week in calendar.monthcalendar(2024, 2): print(week)
#
# Weeks start on Monday, or on the day set by setfirstweekday(). The names are English. There are no HTMLCalendar and no locales.

class IllegalMonthError(ValueError):
    month: int
    def __init__(self, month: int):
        self.month = month
        self.message = f"bad month number {month}; must be 1-12"
    def __repr__(self) -> str: return f"IllegalMonthError({self.month})"
class IllegalWeekdayError(ValueError):
    weekday: int
    def __init__(self, weekday: int):
        self.weekday = weekday
        self.message = f"bad weekday number {weekday}; must be 0 (Monday) to 6 (Sunday)"
    def __repr__(self) -> str: return f"IllegalWeekdayError({self.weekday})"

MONDAY = 0
TUESDAY = 1
WEDNESDAY = 2
THURSDAY = 3
FRIDAY = 4
SATURDAY = 5
SUNDAY = 6
JANUARY = 1
FEBRUARY = 2
EPOCH = 1970
day_name = ["Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday", "Sunday"]
day_abbr = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
month_name = ["", "January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
month_abbr = ["", "Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
mdays = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]

def isleap(year: int) -> bool: return year % 4 == 0 and (year % 100 != 0 or year % 400 == 0)
# Leap years from y1 to y2 - 1
def leapdays(y1: int, y2: int) -> int:
    a, b = y1 - 1, y2 - 1
    return b // 4 - a // 4 - (b // 100 - a // 100) + (b // 400 - a // 400)
# Days from 1 January of year 1, which was a Monday
def _days(year: int, month: int, day: int) -> int:
    y = year - 1
    return y * 365 + y // 4 - y // 100 + y // 400 + sum(mdays[1:month]) + (1 if month > 2 and isleap(year) else 0) + day - 1
# 0 is Monday
def weekday(year: int, month: int, day: int) -> int:
    if not 1 <= month <= 12: raise _bad_month(month)
    if not 1 <= day <= _length(year, month): raise ValueError("day is out of range for month")
    return _days(year, month, day) % 7
def _length(year: int, month: int) -> int: return mdays[month] + (1 if month == 2 and isleap(year) else 0)
def _bad_month(month: int) -> IllegalMonthError: return IllegalMonthError(month)
# (weekday of the first day, number of days)
def monthrange(year: int, month: int) -> (int, int):
    if not 1 <= month <= 12: raise _bad_month(month)
    return (_days(year, month, 1) % 7, _length(year, month))
# Seconds since 1970 of a time tuple in UTC: (year, month, day, hour, minute, second, ...)
def timegm(tuple) -> int: return ((_days(tuple[0], tuple[1], tuple[2]) - 719162) * 24 + tuple[3]) * 3600 + tuple[4] * 60 + int(tuple[5])

class Calendar:
    firstweekday: int = 0
    def __init__(self, firstweekday: int = 0): self.firstweekday = firstweekday
    def getfirstweekday(self) -> int: return self.firstweekday % 7
    def setfirstweekday(self, firstweekday: int): self.firstweekday = firstweekday
    def iterweekdays(self) -> list[int]: return [(self.firstweekday + i) % 7 for i in range(7)]
    # Days of the weeks that contain the month; 0 for days of other months
    def itermonthdays(self, year: int, month: int) -> list[int]:
        first, n = monthrange(year, month)
        before = (first - self.firstweekday) % 7
        days = [0] * before + list(range(1, n + 1))
        return days + [0] * (-len(days) % 7)
    def itermonthdays2(self, year: int, month: int) -> list[(int, int)]: return [(d, (self.firstweekday + i) % 7) for i, d in enumerate(self.itermonthdays(year, month))]
    def monthdayscalendar(self, year: int, month: int) -> list[list[int]]:
        d = self.itermonthdays(year, month)
        return [d[i:i + 7] for i in range(0, len(d), 7)]
    def monthdays2calendar(self, year: int, month: int) -> list[list[(int, int)]]:
        d = self.itermonthdays2(year, month)
        return [d[i:i + 7] for i in range(0, len(d), 7)]
    def yeardayscalendar(self, year: int, width: int = 3) -> list[list[list[list[int]]]]:
        months = [self.monthdayscalendar(year, m) for m in range(1, 13)]
        return [months[i:i + width] for i in range(0, 12, width)]

class TextCalendar(Calendar):
    def formatday(self, day: int, weekday: int, width: int) -> str: return ("" if day == 0 else f"{day:2d}").center(width)
    def formatweek(self, theweek: list[(int, int)], width: int) -> str: return " ".join([self.formatday(d, w, width) for d, w in theweek])
    def formatweekday(self, day: int, width: int) -> str: return (day_name if width >= 9 else day_abbr)[day][:width].center(width)
    def formatweekheader(self, width: int) -> str: return " ".join([self.formatweekday(i, width) for i in self.iterweekdays()])
    def formatmonthname(self, theyear: int, themonth: int, width: int, withyear: bool = True) -> str: return (month_name[themonth] + (f" {theyear}" if withyear else "")).center(width)
    def formatmonth(self, theyear: int, themonth: int, w: int = 0, l: int = 0) -> str:
        width, lines = max(2, w), max(1, l)
        s = self.formatmonthname(theyear, themonth, 7 * (width + 1) - 1).rstrip() + "\n" * lines + self.formatweekheader(width).rstrip() + "\n" * lines
        for week in self.monthdays2calendar(theyear, themonth): s += self.formatweek(week, width).rstrip() + "\n" * lines
        return s
    def prmonth(self, theyear: int, themonth: int, w: int = 0, l: int = 0): print(self.formatmonth(theyear, themonth, w, l), end="")
    def formatyear(self, theyear: int, w: int = 2, l: int = 1, c: int = 6, m: int = 3) -> str:
        width, lines, gap = max(2, w), max(1, l), max(2, c)
        column = (width + 1) * 7 - 1
        out = str(theyear).center(column * m + gap * (m - 1)).rstrip() + "\n" * lines
        header = self.formatweekheader(width)
        for first in range(1, 13, m):
            months = list(range(first, min(first + m, 13)))
            out += "\n" * lines + _columns([self.formatmonthname(theyear, k, column, False) for k in months], column, gap).rstrip() + "\n" * lines
            out += _columns([header for _ in months], column, gap).rstrip() + "\n" * lines
            weeks = [self.monthdays2calendar(theyear, k) for k in months]
            for j in range(max([len(x) for x in weeks])):
                out += _columns([self.formatweek(x[j], width) if j < len(x) else "" for x in weeks], column, gap).rstrip() + "\n" * lines
        return out
    def pryear(self, theyear: int, w: int = 0, l: int = 0, c: int = 6, m: int = 3): print(self.formatyear(theyear, w, l, c, m), end="")
def _columns(cols: list[str], width: int, gap: int) -> str: return (" " * gap).join([c.center(width) for c in cols])

_text = TextCalendar(0)
def setfirstweekday(firstweekday: int):
    if not 0 <= firstweekday <= 6: raise IllegalWeekdayError(firstweekday)
    _text.firstweekday = firstweekday
def firstweekday() -> int: return _text.firstweekday
def monthcalendar(year: int, month: int) -> list[list[int]]: return _text.monthdayscalendar(year, month)
def month(theyear: int, themonth: int, w: int = 0, l: int = 0) -> str: return _text.formatmonth(theyear, themonth, w, l)
def prmonth(theyear: int, themonth: int, w: int = 0, l: int = 0): _text.prmonth(theyear, themonth, w, l)
def calendar(theyear: int, w: int = 2, l: int = 1, c: int = 6, m: int = 3) -> str: return _text.formatyear(theyear, w, l, c, m)
def prcal(theyear: int, w: int = 0, l: int = 0, c: int = 6, m: int = 3): _text.pryear(theyear, w, l, c, m)
def weekheader(width: int) -> str: return _text.formatweekheader(width)
