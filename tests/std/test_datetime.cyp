from datetime import date, time, datetime, timedelta, timezone, UTC, MAXYEAR

extern def cys_time_now() -> float

def fails(f: fn() -> None) -> str:
    try: f()
    except Exception as e: return f"{type(e)}: {e}"
    return "no error"

test "date":
    d = date(2024, 2, 29)
    assert (d.year, d.month, d.day, d.weekday(), d.isoweekday()) == (2024, 2, 29, 3, 4) and str(d) == "2024-02-29"
    assert repr(d) == "datetime.date(2024, 2, 29)" and d.toordinal() == 738945 and date.fromordinal(738945) == d
    assert d + timedelta(days=1) == date(2024, 3, 1) and timedelta(days=1) + d == date(2024, 3, 1) and d - timedelta(days=366) == date(2023, 2, 28)
    assert (date(2024, 3, 1) - date(2023, 3, 1)).days == 366 and d.replace(year=2020, day=1) == date(2020, 2, 1)
    assert d < date(2024, 3, 1) and d >= d and max(d, date(1, 1, 1)) == d and len({d, date(2024, 2, 29)}) == 1
    assert d.strftime("%d %B %Y, %a week %V, day %j") == "29 February 2024, Thu week 09, day 060"
    iso = date(2021, 1, 3).isocalendar()
    assert (iso.year, iso.week, iso.weekday) == (2020, 53, 7) and date.fromisocalendar(2020, 53, 7) == date(2021, 1, 3)
    assert date.today() == datetime.now().date() and date(MAXYEAR, 12, 31).toordinal() == 3652059 and date(1, 1, 1).toordinal() == 1
    assert sorted([date(2, 1, 1), date(1, 1, 1)])[0] == date(1, 1, 1)

test "date errors":
    assert fails(lambda: print(date(2023, 2, 29))) == "ValueError: day is out of range for month"
    assert fails(lambda: print(date(2023, 13, 1))) == "ValueError: month must be in 1..12"
    assert fails(lambda: print(date(0, 1, 1))) == "ValueError: year 0 is out of range"
    assert fails(lambda: print(date(9999, 12, 31) + timedelta(days=1))) == "OverflowError: date value out of range"
    assert fails(lambda: print(datetime(1, 1, 1) - timedelta(microseconds=1))) == "OverflowError: date value out of range"
    assert fails(lambda: print(datetime(2020, 1, 1, 24))) == "ValueError: hour must be in 0..23"
    assert fails(lambda: print(time(0, 60))) == "ValueError: minute must be in 0..59"
    assert fails(lambda: print(date.fromisocalendar(2021, 53, 1))) == "ValueError: Invalid week: 53"

test "timedelta":
    t = timedelta(days=1, hours=2, seconds=3.5)
    assert str(t) == "1 day, 2:00:03.500000" and t.total_seconds() == 93603.5 and (t.days, t.seconds, t.microseconds) == (1, 7203, 500000)
    assert repr(timedelta(hours=-1)) == "datetime.timedelta(days=-1, seconds=82800)" and str(timedelta(hours=-1)) == "-1 day, 23:00:00"
    assert timedelta(weeks=1) == timedelta(7) and timedelta(minutes=1.5) == timedelta(seconds=90) and timedelta(milliseconds=1) == timedelta(0, 0, 1000)
    assert timedelta(hours=1) / timedelta(minutes=20) == 3.0 and timedelta(hours=1) // timedelta(minutes=25) == 2 and timedelta(hours=1) % timedelta(minutes=25) == timedelta(minutes=10)
    assert timedelta(seconds=1) / 4 == timedelta(microseconds=250000) and timedelta(seconds=1) * 1.5 == 3 * timedelta(milliseconds=500)
    assert timedelta(microseconds=5) / 2 == timedelta(microseconds=2) and timedelta(microseconds=7) / 2 == timedelta(microseconds=4)
    assert abs(-t) == t and not timedelta() and timedelta(1) and -t < t and repr(timedelta()) == "datetime.timedelta(0)" and str(timedelta()) == "0:00:00"
    assert fails(lambda: print(t / 0)).startswith("ZeroDivisionError") and fails(lambda: print(timedelta(days=1e9))).startswith("OverflowError")
    total = timedelta()
    for i in range(10): total += timedelta(minutes=i)
    assert total == timedelta(minutes=45)

test "datetime":
    a = datetime(2024, 12, 31, 23, 59, 59, 5)
    b = a + timedelta(seconds=1)
    assert str(b) == "2025-01-01 00:00:00.000005" and repr(b) == "datetime.datetime(2025, 1, 1, 0, 0, 0, 5)" and (b - a) == timedelta(seconds=1)
    assert (b.year, b.month, b.day, b.hour, b.minute, b.second, b.microsecond) == (2025, 1, 1, 0, 0, 0, 5) and b.weekday() == 2
    assert a.isoformat(timespec="minutes") == "2024-12-31T23:59" and a.isoformat(" ", "milliseconds") == "2024-12-31 23:59:59.000"
    assert a.replace(hour=1, microsecond=0) == datetime(2024, 12, 31, 1, 59, 59) and a.date() == date(2024, 12, 31) and a.time() == time(23, 59, 59, 5)
    assert datetime.combine(a.date(), a.time()) == a and a.ctime() == "Tue Dec 31 23:59:59 2024" and a < b and {a: 1}[a] == 1
    n = datetime.now()
    assert abs((datetime.fromtimestamp(n.timestamp()) - n).total_seconds()) < 0.001 and n.year >= 2024 and abs(n.timestamp() - cys_time_now()) < 60 and abs((datetime.now() - n).total_seconds()) < 60

test "timezones":
    e = datetime.fromtimestamp(0, UTC)
    assert datetime.fromtimestamp(0, timezone.utc) == e and timezone.utc == UTC and str(e) == "1970-01-01 00:00:00+00:00" and e.timestamp() == 0 and e.tzname() == "UTC" and datetime.utcfromtimestamp(1.5).second == 1
    ist = timezone(timedelta(hours=5, minutes=30))
    c = e.astimezone(ist)
    assert c.isoformat() == "1970-01-01T05:30:00+05:30" and c == e and hash(c) == hash(e) and c.utcoffset() == timedelta(hours=5.5) and str(ist) == "UTC+05:30"
    assert c - e == timedelta() and c.with_tz(None) - datetime(1970, 1, 1) == timedelta(hours=5.5) and str(timezone(timedelta(hours=-3), "BRT")) == "BRT"
    assert repr(c) == "datetime.datetime(1970, 1, 1, 5, 30, tzinfo=datetime.timezone(datetime.timedelta(seconds=19800)))"
    assert fails(lambda: print(e < datetime(2000, 1, 1))) == "TypeError: can't compare offset-naive and offset-aware datetimes"
    assert fails(lambda: print(e - datetime(2000, 1, 1))) == "TypeError: can't subtract offset-naive and offset-aware datetimes"
    assert datetime(1970, 1, 1).replace(tzinfo=timezone.utc) == e and e.replace(year=1971).tzinfo == UTC and e != datetime(1970, 1, 1) and fails(lambda: print(timezone(timedelta(days=1)))).startswith("ValueError")
    assert abs((datetime.now(UTC).with_tz(None) - datetime.utcnow()).total_seconds()) < 60
    assert abs((datetime.now(UTC) - datetime.now().astimezone()).total_seconds()) < 60 and datetime(2020, 7, 1).astimezone(UTC).timestamp() == datetime(2020, 7, 1).timestamp()

test "fromisoformat":
    for s, want in [("2024-01-02", "2024-01-02 00:00:00"), ("20240102", "2024-01-02 00:00:00"), ("2024-01-02T03:04", "2024-01-02 03:04:00"),
                    ("2024-01-02 03", "2024-01-02 03:00:00"), ("20240102T030405", "2024-01-02 03:04:05"), ("2024-01-02T03:04:05.1", "2024-01-02 03:04:05.100000"),
                    ("2024-01-02T03:04:05,1234567", "2024-01-02 03:04:05.123456"), ("2024-01-02T03:04:05Z", "2024-01-02 03:04:05+00:00"),
                    ("2024-01-02T03:04:05-07:30", "2024-01-02 03:04:05-07:30"), ("2024-W01-2T10:00", "2024-01-02 10:00:00"), ("2024W012T10", "2024-01-02 10:00:00"),
                    ("2024-W01", "2024-01-01 00:00:00"), ("2024-01-02T03:04+0530", "2024-01-02 03:04:00+05:30")]:
        assert str(datetime.fromisoformat(s)) == want, s
    for s in ["", "2024", "2024-1-2", "2024-01-02T", "2024-01-02T3", "2024-01-02T03:4", "2024-01-02T03:04:05.", "2024-01-02T03:04:05.x", "2024-01-02T03:04+", "2024/01/02",
              "2024-01-02T03:04:05.123456x", "abcd-ef-gh", "٢٠٢٤-01-02"]:
        assert fails(lambda: print(datetime.fromisoformat(s))) == f"ValueError: Invalid isoformat string: {s!r}", s
    assert fails(lambda: print(datetime.fromisoformat("2024-02-30"))) == "ValueError: day is out of range for month"
    assert date.fromisoformat("2024-02-29") == date(2024, 2, 29) and time.fromisoformat("04:05:06.5").microsecond == 500000
    assert fails(lambda: print(date.fromisoformat("2024-02-29T01"))).startswith("ValueError") and fails(lambda: print(time.fromisoformat("4:05"))).startswith("ValueError")

test "strptime":
    for s, f, want in [("28/02/24 11:05 PM", "%d/%m/%y %I:%M %p", "2024-02-28 23:05:00"), ("Feb 3, 1999", "%b %d, %Y", "1999-02-03 00:00:00"),
                       ("sunday 3 MARCH 2024", "%A %d %B %Y", "2024-03-03 00:00:00"), ("12 AM", "%I %p", "1900-01-01 00:00:00"), ("2024-060", "%Y-%j", "2024-02-29 00:00:00"),
                       ("2024-01-01T00:00:00.25+0200", "%Y-%m-%dT%H:%M:%S.%f%z", "2024-01-01 00:00:00.250000+02:00"), ("100%  5", "100%% %d", "1900-01-05 00:00:00"),
                       ("Tue Dec  5 01:02:03 2023", "%c", "2023-12-05 01:02:03"), ("2020 53 7", "%G %V %u", "2021-01-03 00:00:00"), ("69", "%y", "1969-01-01 00:00:00")]:
        assert str(datetime.strptime(s, f)) == want, s
    assert fails(lambda: print(datetime.strptime("2024", "%Y-%m"))) == "ValueError: time data '2024' does not match format '%Y-%m'"
    assert fails(lambda: print(datetime.strptime("2024 x", "%Y"))) == "ValueError: unconverted data remains:  x"
    assert fails(lambda: print(datetime.strptime("30 02", "%d %m"))) == "ValueError: day is out of range for month"
    assert fails(lambda: print(datetime.strptime("1", "%q"))) == "ValueError: 'q' is a bad directive in format '%q'"
    assert date(2020, 1, 1).strftime("%Q %-d/%-m %_d %5Y %^b %e%") == "%Q 1/1  1 02020 JAN  1%"

def later(d: datetime) -> datetime: return (d + timedelta(days=1)).astimezone(timezone(timedelta(hours=1))).astimezone(timezone.utc)
test "format specs":
    d = datetime(2024, 2, 29, 7, 5, 9)
    assert f"{d:%d.%m.%Y %H:%M}" == "29.02.2024 07:05" and f"{d.date():%B %d, %Y}" == "February 29, 2024" and f"{d.time():%H-%M-%S}" == "07-05-09"
    assert f"{d}" == "2024-02-29 07:05:09" and f"[{d.date()!s:>12}]" == "[  2024-02-29]"

test "usable in spawned threads":
    t = spawn later(datetime(2024, 2, 28, tzinfo=UTC))
    assert t.join() == datetime(2024, 2, 29, tzinfo=UTC)
