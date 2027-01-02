# Dates and times, like Python's datetime: date, time, datetime, timedelta, timezone.
#
#     from datetime import datetime, timedelta, UTC
#     d = datetime.strptime("2024-02-28 23:30", "%Y-%m-%d %H:%M") + timedelta(hours=1)
#     print(d.isoformat(), d.weekday(), datetime.now(UTC))
#
# All types are small values (structs): they are copied, compared and hashed by value and cost no allocation.
# Differences from Python: timezones are fixed offsets and their type is tzinfo (timezone.utc and timezone(...) create them);
# there is no date.min, use MINYEAR; datetime is not a subclass of date (use .date()); a timedelta holds at most 106 million days;
# mixing naive and aware values raises TypeError; `fold` does not exist (an ambiguous local time means the earlier one).

from _timetuple import struct_time as _struct_time

extern def cys_platform() -> str threadsafe
extern def cys_time_now() -> float threadsafe
extern def cys_utc_offset(unix: int) -> int threadsafe
extern def cys_zone_name(unix: int, summer: bool) -> str threadsafe
extern "math.h" def fma(a: float, b: float, c: float) -> float

MINYEAR = 1
MAXYEAR = 9999

_SEC = 1_000_000                    # microseconds
_DAY = 86_400_000_000
_EPOCH = 719_163                    # ordinal of 1970-01-01
_LAST = 3_652_059                   # ordinal of 9999-12-31
_DAYS = "Monday Tuesday Wednesday Thursday Friday Saturday Sunday"
_MONTHS = "January February March April May June July August September October November December"

# ---------------------------------------------------------------- calendar arithmetic

def _leap(y: int) -> bool: return y % 4 == 0 and (y % 100 != 0 or y % 400 == 0)
def _month_len(y: int, m: int) -> int: return (29 if _leap(y) else 28) if m == 2 else 30 if m == 4 or m == 6 or m == 9 or m == 11 else 31

# Day number with 1 = 0001-01-01. The year is counted from March, so that the leap day comes last.
def _ordinal(y: int, m: int, d: int) -> int:
    if m <= 2:
        y -= 1
        m += 12
    return y * 365 + y // 4 - y // 100 + y // 400 + (153 * (m - 3) + 2) // 5 + d - 306

def _civil(n: int) -> (int, int, int):
    z = n + 305
    era = z // 146097
    doe = z - era * 146097
    yoe = (doe - doe // 1460 + doe // 36524 - doe // 146096) // 365
    doy = doe - (365 * yoe + yoe // 4 - yoe // 100)
    mp = (5 * doy + 2) // 153
    m = mp + 3 if mp < 10 else mp - 9
    return (yoe + era * 400 + (1 if m <= 2 else 0), m, doy - (153 * mp + 2) // 5 + 1)

def _check_date(y: int, m: int, d: int) -> int:
    if y < MINYEAR or y > MAXYEAR: raise ValueError(f"year {y} is out of range")
    if m < 1 or m > 12: raise ValueError("month must be in 1..12")
    if d < 1 or d > _month_len(y, m): raise ValueError("day is out of range for month")
    return _ordinal(y, m, d)

def _check_time(h: int, m: int, s: int, us: int) -> int:
    if h < 0 or h > 23: raise ValueError("hour must be in 0..23")
    if m < 0 or m > 59: raise ValueError("minute must be in 0..59")
    if s < 0 or s > 59: raise ValueError("second must be in 0..59")
    if us < 0 or us > 999999: raise ValueError("microsecond must be in 0..999999")
    return ((h * 60 + m) * 60 + s) * _SEC + us

# Ordinal of the Monday that starts ISO week 1 of a year.
def _iso_start(y: int) -> int:
    jan4 = _ordinal(y, 1, 4)
    return jan4 - (jan4 + 6) % 7

# ---------------------------------------------------------------- timedelta

struct timedelta:
    _us: int
    # Every argument may be a fraction; the sum is rounded to microseconds.
    def __init__(self, days: float = 0, seconds: float = 0, microseconds: float = 0, milliseconds: float = 0, minutes: float = 0,
                 hours: float = 0, weeks: float = 0):
        us = 0
        rest = 0.0
        if days != 0: us, rest = _split(days, _DAY, us, rest)
        if seconds != 0: us, rest = _split(seconds, _SEC, us, rest)
        if microseconds != 0: us, rest = _split(microseconds, 1, us, rest)
        if milliseconds != 0: us, rest = _split(milliseconds, 1000, us, rest)
        if minutes != 0: us, rest = _split(minutes, 60 * _SEC, us, rest)
        if hours != 0: us, rest = _split(hours, 3600 * _SEC, us, rest)
        if weeks != 0: us, rest = _split(weeks, 7 * _DAY, us, rest)
        self._us = us + (round(rest) if rest != 0 else 0)
    @property
    def days(self) -> int: return self._us // _DAY
    @property
    def seconds(self) -> int: return self._us % _DAY // _SEC
    @property
    def microseconds(self) -> int: return self._us % _SEC
    def total_seconds(self) -> float: return self._us // _SEC + self._us % _SEC / 1e6      # exact for long spans too
    # Also timedelta + date and timedelta + datetime.
    def __add__(self, o):
        if isinstance(o, timedelta): return _delta(self._us + o._us)
        else: return o + self
    def __sub__(self, o: timedelta) -> timedelta: return _delta(self._us - o._us)
    def __neg__(self) -> timedelta: return _delta(-self._us)
    def __abs__(self) -> timedelta: return _delta(abs(self._us))
    def __mul__(self, k) -> timedelta:
        if isinstance(k, int): return _delta(self._us * k)
        else: return _delta(_mul_float(self._us, k))
    def __rmul__(self, k) -> timedelta: return self * k
    # timedelta / timedelta is a float, timedelta / number a timedelta; // likewise with an int.
    def __truediv__(self, o):
        if isinstance(o, timedelta): return self._us / o._us
        elif isinstance(o, int): return _delta(_div_even(self._us, o))
        else: return _delta(_div_float(self._us, o))
    def __floordiv__(self, o):
        if isinstance(o, timedelta): return self._us // o._us
        else: return _delta(self._us // o)
    def __mod__(self, o: timedelta) -> timedelta: return _delta(self._us % o._us)
    def __eq__(self, o: timedelta) -> bool: return self._us == o._us
    def __lt__(self, o: timedelta) -> bool: return self._us < o._us
    def __hash__(self) -> int: return hash(self._us)
    def __bool__(self) -> bool: return self._us != 0
    def __str__(self) -> str:
        s = self.seconds
        r = f"{s // 3600}:{s // 60 % 60:02d}:{s % 60:02d}"
        if self.microseconds: r += f".{self.microseconds:06d}"
        d = self.days
        return r if d == 0 else f"{d} day{'' if abs(d) == 1 else 's'}, {r}"
    def __repr__(self) -> str:
        parts: list[str] = []
        if self.days: parts.append(f"days={self.days}")
        if self.seconds: parts.append(f"seconds={self.seconds}")
        if self.microseconds: parts.append(f"microseconds={self.microseconds}")
        return f"datetime.timedelta({', '.join(parts) if parts else '0'})"

def _split(v: float, unit: int, us: int, rest: float) -> (int, float):
    whole = int(v)
    return (us + whole * unit, rest + (v - whole) * unit)
def _delta(us: int) -> timedelta:
    r = timedelta()
    r._us = us
    return r
# a / b rounded half to even
def _div_even(a: int, b: int) -> int:
    q, r = divmod(a, b)
    twice = abs(r) * 2
    return q + 1 if twice > abs(b) or (twice == abs(b) and q % 2 == 1) else q

# a * k and a / k rounded half to even as if computed exactly (fma gives the rounding error of the product)
def _mul_float(a: int, k: float) -> int:
    p = a * k
    q = round(p)
    e = (p - q) + fma(float(a), k, -p)
    return q + (1 if e > 0.5 or (e == 0.5 and q % 2 == 1) else -1 if e < -0.5 or (e == -0.5 and q % 2 == 1) else 0)
def _div_float(a: int, k: float) -> int:
    q = round(a / k)
    e = fma(-float(q), k, float(a)) / k
    return q + (1 if e > 0.5 or (e == 0.5 and q % 2 == 1) else -1 if e < -0.5 or (e == -0.5 and q % 2 == 1) else 0)

# ---------------------------------------------------------------- timezone

# A fixed offset from UTC; created with timezone(...).
struct tzinfo:
    _off: int                       # microseconds east of UTC
    _name: str
    def __init__(self, offset: timedelta, name: str = ""):
        if abs(offset._us) >= _DAY: raise ValueError(f"offset must be a timedelta strictly between -timedelta(hours=24) and timedelta(hours=24), not {offset!r}.")
        self._off = offset._us
        self._name = name
    def utcoffset(self, dt: datetime? = None) -> timedelta: return _delta(self._off)
    def dst(self, dt: datetime? = None) -> timedelta?: return None
    def tzname(self, dt: datetime? = None) -> str: return self._name if self._name else "UTC" + (_offset(self._off, ":") if self._off else "")
    def __eq__(self, o: tzinfo) -> bool: return self._off == o._off
    def __hash__(self) -> int: return hash(self._off)
    def __str__(self) -> str: return self.tzname()
    def __repr__(self) -> str:
        if self._name: return f"datetime.timezone({_delta(self._off)!r}, {self._name!r})"
        return "datetime.timezone.utc" if self._off == 0 else f"datetime.timezone({_delta(self._off)!r})"

UTC = tzinfo(timedelta())
# For replace(): a timezone that was not given stays, and tzinfo=None takes it away
struct _Keep:
    keep: bool = True
def _zone(new, old: tzinfo?) -> tzinfo?:
    if isinstance(new, _Keep): return old
    else: return new

# timezone.utc and timezone(offset, name) as in Python, but for a type annotation write tzinfo.
struct _Timezone:
    utc: tzinfo
    def __call__(self, offset: timedelta, name: str = "") -> tzinfo: return tzinfo(offset, name)
    def __repr__(self) -> str: return "<timezone>"
timezone = _Timezone(UTC)

# +HH:MM[:SS[.ffffff]]
def _offset(off: int, colon: str) -> str:
    a = abs(off)
    s = a // _SEC
    r = f"{'-' if off < 0 else '+'}{s // 3600:02d}{colon}{s // 60 % 60:02d}"
    if a % (60 * _SEC): r += f"{colon}{s % 60:02d}"
    if a % _SEC: r += f".{a % _SEC:06d}"
    return r

# ---------------------------------------------------------------- date

struct IsoDate:                     # result of isocalendar()
    year: int
    week: int
    weekday: int
    def __getitem__(self, i: int) -> int: return [self.year, self.week, self.weekday][i]
    def __len__(self) -> int: return 3
    def __iter__(self) -> Iterator[int]:
        yield self.year
        yield self.week
        yield self.weekday

struct date:
    _d: int
    def __init__(self, year: int, month: int, day: int): self._d = _check_date(year, month, day)
    @staticmethod
    def today() -> date: return datetime.now().date()
    @staticmethod
    def fromtimestamp(t: float) -> date: return datetime.fromtimestamp(t).date()
    @staticmethod
    def fromordinal(n: int) -> date:
        if n < 1 or n > _LAST: raise ValueError(f"ordinal {n} is out of range")
        return _date(n)
    # YYYY-MM-DD, YYYYMMDD, YYYY-Www-D or YYYYWwwD
    @staticmethod
    def fromisoformat(s: str) -> date:
        d = _parse_date(s, len(s))
        if not d: raise ValueError(f"Invalid isoformat string: {s!r}")
        return _date(_check_date(d[0], d[1], d[2]))
    @staticmethod
    def fromisocalendar(year: int, week: int, day: int) -> date: return _date(_iso_day(year, week, day))
    @property
    def year(self) -> int: return _civil(self._d)[0]
    @property
    def month(self) -> int: return _civil(self._d)[1]
    @property
    def day(self) -> int: return _civil(self._d)[2]
    def toordinal(self) -> int: return self._d
    def weekday(self) -> int: return (self._d + 6) % 7
    def isoweekday(self) -> int: return (self._d + 6) % 7 + 1
    def isocalendar(self) -> IsoDate:
        y = self.year
        if self._d < _iso_start(y): y -= 1
        elif self._d >= _iso_start(y + 1): y += 1
        n = self._d - _iso_start(y)
        return IsoDate(y, n // 7 + 1, n % 7 + 1)
    def replace(self, year: int? = None, month: int? = None, day: int? = None) -> date:
        y, m, d = _civil(self._d)
        return date(year ?? y, month ?? m, day ?? d)
    def isoformat(self) -> str:
        y, m, d = _civil(self._d)
        return f"{y:04d}-{m:02d}-{d:02d}"
    def strftime(self, fmt: str) -> str: return _format(fmt, self._d, 0, None)
    def __format__(self, spec: str) -> str: return self.strftime(spec) if spec else str(self)      # f"{day:%d %B}"
    def ctime(self) -> str: return _format("%a %b %e %H:%M:%S %Y", self._d, 0, None)
    def timetuple(self) -> _struct_time: return _tuple_of(self._d, 0, -1)
    @staticmethod
    def strptime(s: str, fmt: str) -> date: return _strptime(s, fmt).date()
    def __add__(self, o: timedelta) -> date: return _date(self._d + o.days)
    # date - date is a timedelta, date - timedelta a date
    def __sub__(self, o):
        if isinstance(o, date): return _delta((self._d - o._d) * _DAY)
        else: return _date(self._d - o.days)
    def __eq__(self, o: date) -> bool: return self._d == o._d
    def __lt__(self, o: date) -> bool: return self._d < o._d
    def __hash__(self) -> int: return hash(self._d)
    def __str__(self) -> str: return self.isoformat()
    def __repr__(self) -> str:
        y, m, d = _civil(self._d)
        return f"datetime.date({y}, {m}, {d})"

def _tuple_of(ord: int, s: int, dst: int) -> _struct_time:
    y, m, d = _civil(ord)
    return _struct_time(y, m, d, s // 3600, s // 60 % 60, s % 60, (ord + 6) % 7, ord - _ordinal(y, 1, 1) + 1, dst)
def _date(n: int) -> date:
    if n < 1 or n > _LAST: raise OverflowError("date value out of range")
    r = date(1, 1, 1)
    r._d = n
    return r

def _iso_day(y: int, w: int, d: int) -> int:
    if y < MINYEAR or y > MAXYEAR: raise ValueError(f"Year is out of range: {y}")
    if w < 1 or w > (_iso_start(y + 1) - _iso_start(y)) // 7: raise ValueError(f"Invalid week: {w}")
    if d < 1 or d > 7: raise ValueError(f"Invalid weekday: {d} (range is [1, 7])")
    return _iso_start(y) + (w - 1) * 7 + d - 1

# ---------------------------------------------------------------- time of day

struct time:
    _us: int
    tzinfo: tzinfo?
    def __init__(self, hour: int = 0, minute: int = 0, second: int = 0, microsecond: int = 0, tzinfo: tzinfo? = None):
        self._us = _check_time(hour, minute, second, microsecond)
        self.tzinfo = tzinfo
    @staticmethod
    def strptime(s: str, fmt: str) -> time: return _strptime(s, fmt).timetz()
    @staticmethod
    def fromisoformat(s: str) -> time:
        t = _parse_time(s, 1 if _at(s, 0, "T") else 0)
        if not t.clock: raise ValueError(f"Invalid isoformat string: {s!r}")
        tz = t.zone()
        return _time(_check_time(t.clock[0], t.clock[1], t.clock[2], t.clock[3]), tz)
    @property
    def hour(self) -> int: return self._us // (3600 * _SEC)
    @property
    def minute(self) -> int: return self._us // (60 * _SEC) % 60
    @property
    def second(self) -> int: return self._us // _SEC % 60
    @property
    def microsecond(self) -> int: return self._us % _SEC
    def replace(self, hour: int? = None, minute: int? = None, second: int? = None, microsecond: int? = None, tzinfo=_Keep()) -> time:
        return time(hour ?? self.hour, minute ?? self.minute, second ?? self.second, microsecond ?? self.microsecond, _zone(tzinfo, self.tzinfo))
    # timespec: auto, hours, minutes, seconds, milliseconds, microseconds
    def isoformat(self, timespec: str = "auto") -> str: return _iso_time(self._us, timespec) + _iso_zone(self.tzinfo)
    def strftime(self, fmt: str) -> str: return _format(fmt, _ordinal(1900, 1, 1), self._us, self.tzinfo)
    def __format__(self, spec: str) -> str: return self.strftime(spec) if spec else str(self)
    def _key(self) -> int:
        z = self.tzinfo
        return self._us if z is None else self._us - z._off
    def __eq__(self, o: time) -> bool: return (self.tzinfo is None) == (o.tzinfo is None) and self._key() == o._key()
    def __lt__(self, o: time) -> bool:
        if (self.tzinfo is None) != (o.tzinfo is None): raise TypeError("can't compare offset-naive and offset-aware times")
        return self._key() < o._key()
    def __hash__(self) -> int: return hash(self._key())
    def __str__(self) -> str: return self.isoformat()
    def __repr__(self) -> str: return f"datetime.time({self.hour}, {self.minute}{_tail(self._us)}{_zone_repr(self.tzinfo)})"

def _time(us: int, tz: tzinfo?) -> time:
    r = time(0, 0, 0, 0, tz)
    r._us = us
    return r
def _tail(us: int) -> str:
    s, f = us // _SEC % 60, us % _SEC
    return (f", {s}" if s or f else "") + (f", {f}" if f else "")
def _zone_repr(z: tzinfo?) -> str: return "" if z is None else f", tzinfo={z!r}"
def _iso_zone(z: tzinfo?) -> str: return "" if z is None else _offset(z._off, ":")

def _iso_time(us: int, spec: str) -> str:
    s, f = us // _SEC, us % _SEC
    r = f"{s // 3600:02d}:{s // 60 % 60:02d}:{s % 60:02d}"
    match spec:
        case "auto": return f"{r}.{f:06d}" if f else r
        case "seconds": return r
        case "milliseconds": return f"{r}.{f // 1000:03d}"
        case "microseconds": return f"{r}.{f:06d}"
        case "minutes": return r[:5]
        case "hours": return r[:2]
        case _: raise ValueError("Unknown timespec value")

# ---------------------------------------------------------------- datetime

struct datetime:
    _us: int                        # local time in microseconds since 0001-01-01
    tzinfo: tzinfo?
    def __init__(self, year: int, month: int, day: int, hour: int = 0, minute: int = 0, second: int = 0, microsecond: int = 0,
                 tzinfo: tzinfo? = None):
        self._us = (_check_date(year, month, day) - 1) * _DAY + _check_time(hour, minute, second, microsecond)
        self.tzinfo = tzinfo
    # The current time: local and naive without an argument, aware with one.
    @staticmethod
    def now(tz: tzinfo? = None) -> datetime: return _from_unix(_unix_us(cys_time_now()), tz)
    @staticmethod
    def today() -> datetime: return datetime.now()
    @staticmethod
    def utcnow() -> datetime: return _dt((_EPOCH - 1) * _DAY + _unix_us(cys_time_now()), None)
    @staticmethod
    def fromtimestamp(t: float, tz: tzinfo? = None) -> datetime: return _from_unix(_unix_us(t), tz)
    @staticmethod
    def utcfromtimestamp(t: float) -> datetime: return _dt((_EPOCH - 1) * _DAY + _unix_us(t), None)
    @staticmethod
    def combine(d: date, t: time) -> datetime: return _dt((d._d - 1) * _DAY + t._us, t.tzinfo)
    @staticmethod
    def fromordinal(n: int) -> datetime: return _dt((date.fromordinal(n)._d - 1) * _DAY, None)
    # A date, optionally followed by any separator, a time and an offset ("Z", "+02:00").
    @staticmethod
    def fromisoformat(s: str) -> datetime:
        n = 10 if _at(s, 4, "-") else 8                     # length of the date part
        if n == 10 and _at(s, 5, "W") and not _at(s, 8, "-"): n = 8
        elif n == 8 and _at(s, 4, "W") and _digits(s, 7, 1) < 0: n = 7
        d = _parse_date(s, n)
        t = _Parsed([0, 0, 0, 0], None) if len(s) == n else _parse_time(s, n + 1)
        # the form of the whole text first, then the numbers
        if not d or not t.clock: raise ValueError(f"Invalid isoformat string: {s!r}")
        tz = t.zone()
        day = _check_date(d[0], d[1], d[2])
        return _dt((day - 1) * _DAY + _check_time(t.clock[0], t.clock[1], t.clock[2], t.clock[3]), tz)
    @staticmethod
    def strptime(s: str, fmt: str) -> datetime: return _strptime(s, fmt)

    @property
    def year(self) -> int: return _civil(self._us // _DAY + 1)[0]
    @property
    def month(self) -> int: return _civil(self._us // _DAY + 1)[1]
    @property
    def day(self) -> int: return _civil(self._us // _DAY + 1)[2]
    @property
    def hour(self) -> int: return self._us // (3600 * _SEC) % 24
    @property
    def minute(self) -> int: return self._us // (60 * _SEC) % 60
    @property
    def second(self) -> int: return self._us // _SEC % 60
    @property
    def microsecond(self) -> int: return self._us % _SEC
    def date(self) -> date: return _date(self._us // _DAY + 1)
    def time(self) -> time: return _time(self._us % _DAY, None)
    def timetz(self) -> time: return _time(self._us % _DAY, self.tzinfo)
    def toordinal(self) -> int: return self._us // _DAY + 1
    def weekday(self) -> int: return (self._us // _DAY) % 7
    def isoweekday(self) -> int: return (self._us // _DAY) % 7 + 1
    def isocalendar(self) -> IsoDate: return self.date().isocalendar()
    def replace(self, year: int? = None, month: int? = None, day: int? = None, hour: int? = None, minute: int? = None,
                second: int? = None, microsecond: int? = None, tzinfo=_Keep()) -> datetime:
        y, m, d = _civil(self._us // _DAY + 1)
        return datetime(year ?? y, month ?? m, day ?? d, hour ?? self.hour, minute ?? self.minute, second ?? self.second,
                        microsecond ?? self.microsecond, _zone(tzinfo, self.tzinfo))
    # The same clock reading with another timezone, or naive with None, as replace(tzinfo=...)
    def with_tz(self, tz: tzinfo?) -> datetime: return _dt(self._us, tz)

    # Unix time. A naive value is local time, as in Python.
    def timestamp(self) -> float: return self._unix() / 1e6
    def _unix(self) -> int:
        z = self.tzinfo
        t = self._us - (_EPOCH - 1) * _DAY
        return t - z._off if z is not None else _local_to_unix(t // _SEC) * _SEC + t % _SEC
    def timetuple(self) -> _struct_time: return _tuple_of(self.date()._d, self._us % _DAY // _SEC, -1)
    def utctimetuple(self) -> _struct_time:
        z = self.tzinfo
        t = self._us - (0 if z is None else z._off)
        return _tuple_of(t // _DAY + 1, t % _DAY // _SEC, 0)
    # The same moment in another timezone; without an argument in the local one.
    def astimezone(self, tz: tzinfo? = None) -> datetime:
        t = self._unix()
        z = tz ?? tzinfo(_delta(cys_utc_offset(t // _SEC) * _SEC), _local_name(t // _SEC))
        return _dt((_EPOCH - 1) * _DAY + t + z._off, z)
    def utcoffset(self) -> timedelta?:
        z = self.tzinfo
        return None if z is None else z.utcoffset()
    def tzname(self) -> str?:
        z = self.tzinfo
        return None if z is None else z.tzname()

    def isoformat(self, sep: str = "T", timespec: str = "auto") -> str:
        return self.date().isoformat() + sep + _iso_time(self._us % _DAY, timespec) + _iso_zone(self.tzinfo)
    def strftime(self, fmt: str) -> str: return _format(fmt, self._us // _DAY + 1, self._us % _DAY, self.tzinfo)
    def __format__(self, spec: str) -> str: return self.strftime(spec) if spec else str(self)
    def ctime(self) -> str: return self.strftime("%a %b %e %H:%M:%S %Y")
    def __add__(self, o: timedelta) -> datetime: return _dt(self._us + o._us, self.tzinfo)
    # datetime - datetime is a timedelta, datetime - timedelta a datetime
    def __sub__(self, o):
        if isinstance(o, datetime):
            a, b = _pair(self, o, "subtract")
            return _delta(a - b)
        else: return _dt(self._us - o._us, self.tzinfo)
    def __eq__(self, o: datetime) -> bool:
        if (self.tzinfo is None) != (o.tzinfo is None): return False
        a, b = _pair(self, o, "compare")
        return a == b
    def __lt__(self, o: datetime) -> bool:
        a, b = _pair(self, o, "compare")
        return a < b
    def __hash__(self) -> int:
        z = self.tzinfo
        return hash(self._us if z is None else self._us - z._off)
    def __str__(self) -> str: return self.isoformat(" ")
    def __repr__(self) -> str:
        y, m, d = _civil(self._us // _DAY + 1)
        return f"datetime.datetime({y}, {m}, {d}, {self.hour}, {self.minute}{_tail(self._us)}{_zone_repr(self.tzinfo)})"

def _dt(us: int, tz: tzinfo?) -> datetime:
    if us < 0 or us >= _LAST * _DAY: raise OverflowError("date value out of range")
    r = datetime(1, 1, 1)
    r._us = us
    r.tzinfo = tz
    return r

# Both values on one scale.
def _pair(a: datetime, b: datetime, what: str) -> (int, int):
    x, y = a.tzinfo, b.tzinfo
    if x is None and y is None: return (a._us, b._us)
    if x is None or y is None: raise TypeError(f"can't {what} offset-naive and offset-aware datetimes")
    return (a._us - x._off, b._us - y._off)

def _unix_us(t: float) -> int:
    whole = int(t) if t >= 0 or t == int(t) else int(t) - 1
    return whole * _SEC + round((t - whole) * 1e6)
def _from_unix(us: int, tz: tzinfo?) -> datetime:
    off = tz._off if tz is not None else cys_utc_offset(us // _SEC) * _SEC
    return _dt((_EPOCH - 1) * _DAY + us + off, tz)

# Local seconds since the epoch to Unix time. In a gap or an overlap of daylight saving this does what Python does (fold=0).
# Is it the time of summer at this moment? The offset of the rest of the year is the smaller one of those half a year apart.
def _is_summer(unix: int) -> bool: return cys_utc_offset(unix) > min(cys_utc_offset(unix - 15_800_000), cys_utc_offset(unix + 15_800_000))
def _local_name(unix: int) -> str: return cys_zone_name(unix, _is_summer(unix))
# The offsets of the local zone in seconds and its names, first those of the standard time, then those of the summer: asked in January and July of this year
def _local_zone() -> (int, int, str, str):
    y = _civil(int(cys_time_now()) // 86400 + _EPOCH)[0]
    a, b = _local_to_unix((_ordinal(y, 1, 1) - _EPOCH) * 86400), _local_to_unix((_ordinal(y, 7, 1) - _EPOCH) * 86400)
    if cys_utc_offset(a) > cys_utc_offset(b): a, b = b, a       # south of the equator
    return (cys_utc_offset(a), cys_utc_offset(b), cys_zone_name(a, False), cys_zone_name(b, True))
# What %Z reads, in lower case, the longest first
def _zone_names() -> list[str]:
    winter, summer, a, b = _local_zone()
    return sorted([n for n in {"utc", "gmt", a.lower(), b.lower() if winter != summer else ""} if n], key=lambda n: -len(n))
def _local_to_unix(t: int) -> int:
    a = cys_utc_offset(t)
    u1 = t - a
    t1 = u1 + cys_utc_offset(u1)
    if t1 == t:
        b = cys_utc_offset(u1 - 86400)      # is there an earlier moment with the same reading?
        if a == b: return u1
    else: b = t1 - u1
    u2 = t - b
    if u2 + cys_utc_offset(u2) == t: return u2
    return u1 if t1 == t else max(u1, u2)

# ---------------------------------------------------------------- formatting

# What strftime() needs to know of a point in time
struct _When:
    y: int
    m: int
    d: int
    s: int                  # seconds of the day
    us: int                 # microseconds, -1: %f is unknown, as in time.strftime
    wd: int                 # Monday is 0
    yday: int               # 1-366
    off: str                # %z
    colons: str             # %:z
    zone: str               # %Z
def _format(fmt: str, ord: int, us: int, tz: tzinfo?) -> str:
    y, m, d = _civil(ord)
    return _strftime(fmt, _When(y, m, d, us // _SEC, us % _SEC, (ord + 6) % 7, ord - _ordinal(y, 1, 1) + 1, "" if tz is None else _offset(tz._off, ""), "" if tz is None else _offset(tz._off, ":"),
                                "" if tz is None else tz.tzname()))

# The letters are those of the C library of Linux, on every system: %[flags][width][E or O]letter, for example %-d for a day without zeros in front. What is no
# such letter is copied. On Windows # means the same as -, as in its own library.
def _strftime(fmt: str, w: _When) -> str:
    out: list[str] = []
    n = len(fmt)
    i = 0
    while i < n:
        j = fmt.find("%", i)
        if j < 0:
            out.append(fmt[i:])
            break
        if j > i: out.append(fmt[i:j])
        i = j + 2
        c = fmt[j + 1:j + 2]
        r = _directive(c, w) if c else None
        if r is not None: out.append(r)
        elif c == ":" and fmt[i:i + 1] == "z":
            out.append(w.colons)
            i += 1
        else:
            r, i = _with_flags(fmt, j, w)
            out.append(r)
    return "".join(out)

def _with_flags(fmt: str, j: int, w: _When) -> (str, int):
    n = len(fmt)
    i = j + 1
    pad = ""
    upper = other = False
    while i < n and fmt[i] in "_-0^#":
        if fmt[i] == "^": upper = True
        elif fmt[i] == "#": other = True
        else: pad = fmt[i]
        i += 1
    width = 0
    while i < n and "0" <= fmt[i] <= "9":
        width = min(width * 10 + ord(fmt[i]) - 48, 1 << 20)
        i += 1
    form = fmt[i] if i < n and fmt[i] in "EO" else ""
    if form: i += 1
    c = fmt[i:i + 1]
    i = min(i + 1, n)
    r = _directive(c, w) if c and c != "f" and c not in ("adebBgGhHIjklmMSUVwWDFA" if form == "E" else "aAcDFxXY" if form == "O" else "") else None
    if r is None:                                   # no such thing: it stays as it is
        r = fmt[j:i]
        if other and form == "E" and c in "bh": upper = True
    elif c in "CdegGHIjklmMsSuUVwWyY":
        if c in "ekl":
            r = r.lstrip()
            if pad == "": pad = "_"
        size = 3 if c == "j" else 4 if c in "GY" else 1 if c in "uw" else 2 if c != "s" else 0
        if other and cys_platform() == "windows": pad = "-"
        if pad == "-" or pad == "_": r = r.lstrip("0") or "0"
        if pad == "_": r = r.rjust(size)
        return (r.rjust(width) if pad == "-" or pad == "_" or c == "s" and pad == "" else r.rjust(max(width, size), "0"), i)
    elif other and c in "aAbBh": r = r.upper()
    elif other and c in "pZ": r = r.lower()
    if upper and c != "P" and not (other and c in "pZ"): r = r.upper()
    return (r.rjust(width, "0" if pad == "0" else " "), i)

# None for a letter that means nothing
def _directive(c: str, w: _When) -> str?:
    h = w.s // 3600
    mi = w.s // 60 % 60
    match c:
        case "Y": return f"{w.y:04d}"
        case "m": return f"{w.m:02d}"
        case "d": return f"{w.d:02d}"
        case "H": return f"{h:02d}"
        case "M": return f"{mi:02d}"
        case "S": return f"{w.s % 60:02d}"
        case "f": return f"{w.us:06d}" if w.us >= 0 else None
        case "y": return f"{w.y % 100:02d}"
        case "C": return f"{w.y // 100:02d}"
        case "e": return f"{w.d:2d}"
        case "I": return f"{(h + 11) % 12 + 1:02d}"
        case "k": return f"{h:2d}"
        case "l": return f"{(h + 11) % 12 + 1:2d}"
        case "p": return "AM" if h < 12 else "PM"
        case "P": return "am" if h < 12 else "pm"
        case "a": return _day_name(w.wd)[:3]
        case "A": return _day_name(w.wd)
        case "b" | "h": return _month_name(w.m)[:3]
        case "B": return _month_name(w.m)
        case "j": return f"{w.yday:03d}"
        case "w": return f"{(w.wd + 1) % 7}"
        case "u": return f"{w.wd + 1}"
        case "U": return f"{(w.yday + 6 - (w.wd + 1) % 7) // 7:02d}"
        case "W": return f"{(w.yday + 6 - w.wd) // 7:02d}"
        case "G": return f"{_iso_week(w)[0]:04d}"
        case "g": return f"{_iso_week(w)[0] % 100:02d}"
        case "V": return f"{_iso_week(w)[1]:02d}"
        case "z": return w.off
        case "Z": return w.zone
        case "F": return f"{w.y:04d}-{w.m:02d}-{w.d:02d}"
        case "T" | "X": return f"{h:02d}:{mi:02d}:{w.s % 60:02d}"
        case "R": return f"{h:02d}:{mi:02d}"
        case "r": return f"{(h + 11) % 12 + 1:02d}:{mi:02d}:{w.s % 60:02d} {'AM' if h < 12 else 'PM'}"
        case "D" | "x": return f"{w.m:02d}/{w.d:02d}/{w.y % 100:02d}"
        case "c": return f"{_day_name(w.wd)[:3]} {_month_name(w.m)[:3]} {w.d:2d} {h:02d}:{mi:02d}:{w.s % 60:02d} {w.y:04d}"
        case "s": return str(_local_to_unix(((_ordinal(w.y, w.m, w.d) - _EPOCH) * 86400 + w.s)))
        case "n": return "\n"
        case "t": return "\t"
        case "%": return "%"
        case _: return None
# ISO year and week, from the number of the day in the year and the day of the week
def _iso_week(w: _When) -> (int, int):
    k = (w.yday - w.wd + 9) // 7
    if k < 1: return (w.y - 1, _iso_weeks(w.y - 1))
    if k > 52 and k > _iso_weeks(w.y): return (w.y + 1, 1)
    return (w.y, k)
def _iso_weeks(y: int) -> int: return (_iso_start(y + 1) - _iso_start(y)) // 7

def _day_name(i: int) -> str: return _DAYS.split(" ")[i]
def _month_name(m: int) -> str: return _MONTHS.split(" ")[m - 1]

# ---------------------------------------------------------------- parsing

# The number written with exactly n digits at s[i:], or -1.
def _digits(s: str, i: int, n: int) -> int:
    if i + n > len(s): return -1
    v = 0
    for k in range(i, i + n):
        c = s[k]
        if c < "0" or c > "9": return -1
        v = v * 10 + ord(c) - 48
    return v

def _at(s: str, i: int, c: str) -> bool: return i < len(s) and s[i] == c

# Year, month and day of the ISO date that is the first n characters, [] when it is malformed.
def _parse_date(s: str, n: int) -> list[int]:
    if n > len(s): return []
    y = _digits(s, 0, 4)
    dash = 1 if _at(s, 4, "-") else 0
    if y < 0: return []
    if _at(s, 4 + dash, "W"):
        w = _digits(s, 5 + dash, 2)
        d = 1 if n == 7 + dash else _digits(s, n - 1, 1) if n == 8 + 2 * dash and (dash == 0 or s[8] == "-") else -1
        if w < 0 or d < 0: return []
        a, b, c = _civil(_iso_day(y, w, d))
        return [a, b, c]
    m, d = _digits(s, 4 + dash, 2), _digits(s, 6 + 2 * dash, 2)
    if n != 8 + 2 * dash or m < 0 or d < 0 or (dash == 1 and s[7] != "-"): return []
    return [y, m, d]

# HH[:MM[:SS[.fraction]]], also without colons, in s[i:end]: hour, minute, second and microsecond, [] when it is malformed.
def _clock(s: str, i: int, end: int) -> list[int]:
    colon = i + 2 < end and s[i + 2] == ":"
    h = m = sec = us = k = 0
    while k < 3 and i < end and s[i] != "." and s[i] != ",":
        if k > 0 and colon:
            if s[i] != ":": return []
            i += 1
        v = _digits(s, i, 2) if i + 2 <= end else -1
        if v < 0: return []
        if k == 0: h = v
        elif k == 1: m = v
        else: sec = v
        k += 1
        i += 2
    if i < end:                             # digits beyond microseconds are checked, but do not count
        n = end - i - 1
        if k < 3 or n == 0 or (s[i] != "." and s[i] != ","): return []
        us = _digits(s, i + 1, min(n, 6))
        if us < 0 or (n > 6 and not all("0" <= c <= "9" for c in s[i + 7:end])): return []
        while n < 6:
            us *= 10
            n += 1
    return [h, m, sec, us] if k > 0 else []

# What stands in a text: the numbers of the clock, [] when it is malformed, and the offset in microseconds, None: there is none
struct _Parsed:
    clock: list[int]
    off: int?
    def zone(self) -> tzinfo?:
        off = self.off
        return None if off is None else UTC if off == 0 else tzinfo(_delta(off))
def _parse_time(s: str, i: int) -> _Parsed:
    end = i
    while end < len(s) and s[end] != "+" and s[end] != "-" and s[end] != "Z": end += 1
    t = _clock(s, i, end) if i < len(s) else []
    if not t or end == len(s): return _Parsed(t, None)
    if s[end:] == "Z": return _Parsed(t, 0)
    z = _clock(s, end + 1, len(s)) if s[end] != "Z" else []
    if not z: return _Parsed([], None)
    off = ((z[0] * 60 + z[1]) * 60 + z[2]) * _SEC + z[3]
    return _Parsed(t, -off if s[end] == "-" else off)

# strptime() works like the regular expression that Python makes of the format: blanks stand for any number of blanks, a number may have fewer digits, upper and
# lower case are the same, and where one length of a part does not fit with the rest, the next one is tried.
struct _Part:
    kind: str               # the letter of a directive, " " for blanks, "" for one character
    text: str
_LONG = {"c": "%a %b %d %H:%M:%S %Y", "x": "%m/%d/%y", "X": "%H:%M:%S", "T": "%H:%M:%S", "r": "%I:%M:%S %p", "R": "%H:%M", "D": "%m/%d/%y", "F": "%Y-%m-%d", "n": " ", "t": " "}
_SAME = {"k": "H", "l": "I", "e": "d", "P": "p", "h": "b"}
def _parts(fmt: str, whole: str, out: list[_Part]):
    n = len(fmt)
    i = 0
    while i < n:
        c = fmt[i]
        i += 1
        if c.isspace():
            while i < n and fmt[i].isspace(): i += 1
            out.append(_Part(" ", ""))
            continue
        if c != "%":
            out.append(_Part("", c))
            continue
        while i < n and fmt[i] in "-_0^#": i += 1           # flags and widths say nothing here
        while i < n and "0" <= fmt[i] <= "9": i += 1
        if i + 1 < n and (fmt[i] == "O" and fmt[i + 1] in "dmywCHIMS" or fmt[i:i + 2] == "Ee"): i += 1
        if i == n or fmt[i].isspace(): raise ValueError(f"stray % in format '{whole}'")
        c = _SAME.get(fmt[i], fmt[i])
        i += 1
        if c == "%": out.append(_Part("", "%"))
        elif c in _LONG: _parts(_LONG[c], whole, out)
        elif c in "aAbBdfGHIjmMpSuUVwWyYzZ":
            if any(p.kind == c for p in out): raise ValueError(f"%{c} stands twice in format '{whole}'")
            out.append(_Part(c, ""))
        else: raise ValueError(f"'{c}' is a bad directive in format '{whole}'")

def _one_of(c: str, chars: str) -> bool: return c != "" and c in chars
# The lengths that a part can have at s[i:], the first choice first
def _lengths(c: str, s: str, i: int) -> list[int]:
    a, b = s[i:i + 1], s[i + 1:i + 2]
    two = one = False
    match c:
        case " ":
            n = 0
            while s[i + n:i + n + 1].isspace(): n += 1
            return list(range(n, 0, -1))
        case "d":
            if a == " " and _one_of(b, "123456789"): return [2]
            two = a == "3" and _one_of(b, "01") or _one_of(a, "12") and b.isdecimal() or a == "0" and _one_of(b, "123456789")
            one = _one_of(a, "123456789")
        case "H":
            if a == " " and b.isdecimal(): return [2]
            two = a == "2" and _one_of(b, "0123") or _one_of(a, "01") and b.isdecimal()
            one = a.isdecimal()
        case "I" | "m":
            if c == "I" and a == " " and _one_of(b, "123456789"): return [2]
            two = a == "1" and _one_of(b, "012") or a == "0" and _one_of(b, "123456789")
            one = _one_of(a, "123456789")
        case "M" | "S":
            two = _one_of(a, "012345") and b.isdecimal() or c == "S" and a == "6" and _one_of(b, "01")
            one = a.isdecimal()
        case "U" | "W" | "V":
            two = a == "5" and _one_of(b, "0123") or _one_of(a, "1234") and b.isdecimal() or a == "0" and (_one_of(b, "123456789") if c == "V" else b.isdecimal())
            one = a.isdecimal()
        case "y": two = a.isdecimal() and b.isdecimal()
        case "w": one = _one_of(a, "0123456")
        case "u": one = _one_of(a, "1234567")
        case "Y" | "G": return [4] if len(s) >= i + 4 and s[i:i + 4].isdecimal() else []
        case "j":
            d = s[i + 2:i + 3]
            three = a == "3" and (b == "6" and _one_of(d, "0123456") or _one_of(b, "012345") and d.isdecimal()) or _one_of(a, "12") and b.isdecimal() and d.isdecimal() \
                or a == "0" and (_one_of(b, "123456789") and d.isdecimal() or b == "0" and _one_of(d, "123456789"))
            two = _one_of(a, "123456789") and b.isdecimal() or a == "0" and _one_of(b, "123456789")
            one = _one_of(a, "123456789")
            return ([3] if three else []) + ([2] if two else []) + ([1] if one else [])
        case "f":
            n = 0
            while n < 6 and "0" <= s[i + n:i + n + 1] <= "9": n += 1
            return list(range(n, 0, -1))
        case "z": return _zone_lengths(s, i)
        case _:
            rest = s[i:].lower() if c == "Z" else s[i:i + 9].lower()
            for w in _names(c):
                if rest.startswith(w): return [len(w)]
            return []
    if two and one: return [2, 1]
    return [2] if two else [1] if one else []
def _names(c: str) -> list[str]:
    if c == "p": return ["am", "pm"]
    if c == "Z": return _zone_names()
    all = (_DAYS if c in "aA" else _MONTHS).lower().split(" ")
    return [w[:3] for w in all] if c in "ab" else all
# Z, or +hh:mm with seconds and a fraction behind it
def _zone_lengths(s: str, i: int) -> list[int]:
    if s[i:i + 1] == "Z": return [1]
    if not (_one_of(s[i:i + 1], "+-") and len(s) >= i + 3 and s[i + 1:i + 3].isdecimal()): return []
    k = i + 3
    if s[k:k + 1] == ":": k += 1
    if not (_one_of(s[k:k + 1], "012345") and s[k + 1:k + 2].isdecimal()): return []
    k += 2
    out = [k - i]
    if s[k:k + 1] == ":": k += 1
    if not (_one_of(s[k:k + 1], "012345") and s[k + 1:k + 2].isdecimal()): return out
    k += 2
    out.insert(0, k - i)
    n = 1
    while s[k:k + 1] == "." and n < 7 and s[k + n:k + n + 1].isdecimal():
        n += 1
        out.insert(0, k + n - i)
    return out

class _Scan:
    s: str
    parts: list[_Part]
    got: dict[str, str]
    # Where the parts from number k on end when they begin at s[i:], -1 when they do not fit
    def fit(self, k: int, i: int) -> int:
        while k < len(self.parts):
            p = self.parts[k]
            k += 1
            if p.kind == "":
                c = self.s[i:i + 1]
                if c != p.text and (c == "" or c.lower() != p.text.lower()) and not (p.text == "'" and c == "\u02bc"): return -1
                i += 1
                continue
            ways = _lengths(p.kind, self.s, i)
            for n in ways[:-1]:
                self.got[p.kind] = self.s[i:i + n]
                end = self.fit(k, i + n)
                if end >= 0: return end
            if not ways: return -1
            self.got[p.kind] = self.s[i:i + ways[-1]]
            i += ways[-1]
        return i
    def num(self, c: str, other: int) -> int: return int(self.got[c]) if c in self.got else other

# What strptime() has read, for datetime and for time.strptime
struct _Read:
    y: int
    m: int
    d: int
    hour: int
    minute: int
    sec: int
    us: int
    wd: int
    yday: int
    dst: int
    off: int?               # microseconds east of UTC
    zone: str
def _read_time(s: str, fmt: str) -> _Read:
    p = _Scan(s, [], {})
    _parts(fmt, fmt, p.parts)
    end = p.fit(0, 0)
    if end < 0: raise ValueError(f"time data {s!r} does not match format {fmt!r}")
    if end < len(s): raise ValueError(f"unconverted data remains: {s[end:]}")
    got = p.got
    y = wd = yday = -1
    m = d = 1
    hour = 0
    for part in p.parts:                # of two that say the same thing, such as %Y and %y, the last one counts
        match part.kind:
            case "Y": y = p.num("Y", 0)
            case "y": y = p.num("y", 0) + (2000 if p.num("y", 0) < 69 else 1900)
            case "m": m = p.num("m", 1)
            case "b" | "B": m = _names(part.kind).index(got[part.kind].lower()) + 1
            case "d": d = p.num("d", 1)
            case "H": hour = p.num("H", 0)
            case "I": hour = p.num("I", 0) % 12 + (12 if "p" in got and got["p"].lower() == "pm" else 0)
            case "a" | "A": wd = _names(part.kind).index(got[part.kind].lower())
            case "w": wd = (p.num("w", 0) + 6) % 7
            case "u": wd = p.num("u", 0) - 1
            case "j": yday = p.num("j", 0)
            case _: pass
    off: int? = None
    if "z" in got: off = 0 if got["z"] == "Z" else _zone_offset(got["z"])
    if "G" in got:
        if yday >= 0: raise ValueError("Day of the year directive '%j' is not compatible with ISO year directive '%G'. Use '%Y' instead.")
        if "V" not in got or wd < 0: raise ValueError("ISO year directive '%G' must be used with the ISO week directive '%V' and a weekday directive ('%A', '%a', '%w', or '%u').")
    elif "V" in got:
        if y < 0 or wd < 0: raise ValueError("ISO week directive '%V' must be used with the ISO year directive '%G' and a weekday directive ('%A', '%a', '%w', or '%u').")
        raise ValueError("ISO week directive '%V' is incompatible with the year directive '%Y'. Use the ISO year '%G' instead.")
    leap = y < 0 and m == 2 and d == 29             # the day exists in some year: time.strptime takes it
    if y < 0: y = 1904 if leap else 1900
    if yday < 0 and wd >= 0:
        for part in p.parts:
            c = part.kind
            if c == "U" or c == "W":
                # the first week that counts begins with the first Sunday or Monday
                first = (_ordinal(y, 1, 1) + (6 if c == "W" else 0)) % 7
                day = wd if c == "W" else (wd + 1) % 7
                w = p.num(c, 0)
                yday = 1 + day - first if w == 0 else 1 + (7 - first) % 7 + 7 * (w - 1) + day
        if yday < 0 and "U" not in got and "W" not in got and "G" in got: y, m, d = _civil(_iso_day(p.num("G", 0), p.num("V", 0), wd + 1))
        if ("U" in got or "W" in got) and yday <= 0:
            y -= 1
            yday += 366 if _leap(y) else 365
    if yday < 0: yday = _check_date(y, m, d) - _ordinal(y, 1, 1) + 1
    else: y, m, d = _civil(_date(_check_date(y, 1, 1) + yday - 1)._d)
    if wd < 0: wd = (_ordinal(y, m, d) + 6) % 7
    return _Read(1900 if leap else y, m, d, hour, p.num("M", 0), p.num("S", 0), int(got["f"].ljust(6, "0")) if "f" in got else 0, wd, yday, _summer_of(got["Z"].lower()) if "Z" in got else -1, off, got.get("Z", ""))
# tm_isdst for the name of a zone
def _summer_of(name: str) -> int:
    if name == "utc" or name == "gmt": return 0
    a, b, standard, summer = _local_zone()
    if standard == summer and a != b: return -1
    return 0 if name == standard.lower() else 1
def _zone_offset(z: str) -> int:
    digits = z[1:].partition(".")[0]
    colons = digits.count(":")
    plain = digits.replace(":", "")
    if len(plain) == 6 and colons == 1: raise ValueError(f"Inconsistent use of : in {z}")
    us = ((int(plain[:2]) * 60 + int(plain[2:4])) * 60 + int(plain[4:6] or "0")) * _SEC + int(z.partition(".")[2].ljust(6, "0"))
    return -us if z[0] == "-" else us
def _strptime(s: str, fmt: str) -> datetime:
    r = _read_time(s, fmt)
    off = r.off
    tz: tzinfo? = None
    if off is not None: tz = tzinfo(_delta(off), r.zone) if off != 0 or r.zone else UTC
    return datetime(r.y, r.m, r.d, r.hour, r.minute, r.sec, r.us, tz)
