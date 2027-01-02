# Clocks, waiting and broken-down times, like Python's time.
#
#     start = time.perf_counter()
#     time.sleep(0.1)
#     print(time.perf_counter() - start, time.strftime("%Y-%m-%d %H:%M:%S"))
#
# For calendar arithmetic use the module datetime.

import datetime as _dt
from _timetuple import struct_time

extern def cys_time_now() -> float threadsafe
extern def cys_time_mono() -> float threadsafe
extern def cys_time_ns() -> int threadsafe
extern def cys_sleep(seconds: float) threadsafe
extern def cys_utc_offset(unix: int) -> int threadsafe
extern def cys_cpu_time() -> int threadsafe
extern def cys_platform() -> str threadsafe
_WINDOWS = cys_platform() == "windows"

# Seconds since 1970-01-01 UTC.
def time() -> float: return cys_time_now()
def time_ns() -> int: return int(cys_time_now() * 1e9)
# Seconds of a clock that never goes back, for measuring durations.
def monotonic() -> float: return cys_time_mono()
def monotonic_ns() -> int: return cys_time_ns()
def perf_counter() -> float: return cys_time_mono()
def perf_counter_ns() -> int: return cys_time_ns()
def sleep(seconds: float): cys_sleep(seconds)
# Processor time of this program on all cores, without the time that it slept
def process_time() -> float: return cys_cpu_time() / 1e9
def process_time_ns() -> int: return cys_cpu_time()
def thread_time() -> float: return cys_cpu_time() / 1e9
def thread_time_ns() -> int: return cys_cpu_time()

def _split(d: _dt.datetime, dst: int) -> struct_time:
    first = _dt.date(d.year, 1, 1).toordinal()
    return struct_time(d.year, d.month, d.day, d.hour, d.minute, d.second, d.weekday(), d.toordinal() - first + 1, dst)
def _join(t: struct_time) -> _dt.datetime: return _dt.datetime(t.tm_year, t.tm_mon, t.tm_mday, t.tm_hour, t.tm_min, t.tm_sec)

def gmtime(secs: float? = None) -> struct_time:
    t = _split(_dt.datetime.utcfromtimestamp(secs ?? time()), 0)
    t.tm_zone, t.tm_gmtoff = "UTC" if _WINDOWS else "GMT", 0
    return t
def localtime(secs: float? = None) -> struct_time:
    when = secs ?? time()
    d = _dt.datetime.fromtimestamp(when)
    unix = int(when // 1.0)
    t = _split(d, 1 if _dt._is_summer(unix) else 0)
    t.tm_gmtoff = cys_utc_offset(unix)
    t.tm_zone = _dt._local_name(unix)
    return t
# Unix time of a local time.
def mktime(t: struct_time) -> float: return _join(t).timestamp()
# As in Python the fields are shown as they are, also when they do not fit together: the day of the week may be another one than that of the date.
def strftime(format: str, t: struct_time? = None) -> str:
    w = t ?? localtime()
    known = w.tm_isdst >= 0 or w.tm_zone is not None
    off = _dt._offset(w.tm_gmtoff * 1_000_000, "") if known else ""
    zone = w.tm_zone ?? (tzname[1 if w.tm_isdst > 0 else 0] if known else "")
    if _WINDOWS:                                        # its library asks for the season only
        zone = tzname[0 if w.tm_isdst == 0 else 1]
        off = _dt._offset(-(altzone if w.tm_isdst != 0 and daylight else timezone) * 1_000_000, "")
    return _dt._strftime(format, _dt._When(w.tm_year, w.tm_mon, w.tm_mday, (w.tm_hour * 60 + w.tm_min) * 60 + w.tm_sec, -1, w.tm_wday, w.tm_yday, off, "%:z", zone))
def strptime(text: str, format: str = "%a %b %d %H:%M:%S %Y") -> struct_time:
    r = _dt._read_time(text, format)
    t = struct_time(r.y, r.m, r.d, r.hour, r.minute, r.sec, r.wd, r.yday, r.dst)
    if r.zone: t.tm_zone = r.zone
    t.tm_gmtoff = (r.off ?? 0) // 1_000_000
    return t
def asctime(t: struct_time? = None) -> str: return _join(t ?? localtime()).ctime()
def ctime(secs: float? = None) -> str: return asctime(localtime(secs))
# Seconds that the local time is behind UTC, in winter and in summer, and the names of the zone
def _zone() -> (int, int, (str, str)):
    a, b, standard, summer = _dt._local_zone()
    return (-a, -b, (standard, summer))
timezone, altzone, tzname = _zone()
daylight = 1 if timezone != altzone else 0
if _WINDOWS: altzone = timezone - 3600                  # so it is there, whether the zone has a summer time or not
