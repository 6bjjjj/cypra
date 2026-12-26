# strptime reads as the regular expression does that Python makes of a format
import time
from datetime import datetime, timezone
CASES = [("9999-w33-2", "%G-W%V-%u"), ("2024 3 1", "%Y %W %w"), ("2024 3 1", "%Y %U %w"), ("2024 0 Mon", "%Y %U %a"), ("2023 00 Sun", "%Y %W %a"), ("1  2   2024", "%d %m %Y"), ("1\t2\n2024", "%d %m %Y"), ("1 2 2024", "%d   %m %Y"),
    ("1 22024", "%d %m %Y"), ("112024", "%d%m%Y"), ("1112024", "%d%m%Y"), ("13", "%m%d"), ("11", "%m%d"), ("123", "%H%M"), ("2024-02-30", "%Y-%m-%d"), ("2024-13-01", "%Y-%m-%d"), ("12:30 pm", "%I:%M %p"), ("12:30 AM", "%I:%M %p"), ("0:30 AM", "%I:%M %p"),
    ("+01:0203", "%z"), ("+0102", "%z"), ("-01:02:03.5", "%z"), ("Z", "%z"), ("z", "%z"), ("+2500", "%z"), ("MON", "%a"), ("Mon", "%A"), ("monday", "%A"), ("sat jan  6 05:07:09 2024", "%c"), ("SAT JAN 06 05:07:09 2024", "%c"), ("01/02/03", "%x"), ("1:2:3", "%X"), ("x", "%q"),
    ("2024 366", "%Y %j"), ("2023 366", "%Y %j"), ("2024 60", "%Y %j"), ("99", "%y"), ("68", "%y"), ("5", "%y"), ("5", "%S"), ("61", "%S"), ("62", "%S"), ("2024-01-01 +0530 UTC", "%Y-%m-%d %z %Z"), ("gmt", "%Z"), ("xyz", "%Z"), ("1.5", "%S.%f"), ("1.1234567", "%S.%f"),
    ("50%", "%M%%"), ("A.b", "a.B"), ("ab", "a."), ("2024 25 3", "%G %V %w"), ("2024 25", "%G %V"), ("2024 25 3", "%Y %V %u"), ("2024 1 3", "%G %j %u"), ("", ""), (" ", " "), ("", " "), ("2020 5", "%Y %d %m"), ("it's 5", "it's %H"), ("2024-06-07 ", "%Y-%m-%d"), ("99 2001", "%y %Y"), ("2001 99", "%Y %y"), ("3 Feb", "%m %b")]
for s, f in CASES:
    try: d = repr(datetime.strptime(s, f))
    except ValueError as e: d = f"ValueError {e}"
    try: t = str(tuple(time.strptime(s, f)))
    except ValueError as e: t = f"ValueError {e}"
    print(repr(s), repr(f), d, t)
d = datetime(2024, 3, 1, 5, 6, 7, tzinfo=timezone.utc)
print(d.timetuple(), d.utctimetuple(), d.date().timetuple(), d.timetuple()[:3], d.isocalendar()[1], d.timetuple().tm_yday)
print(time.mktime(datetime(2024, 3, 1).timetuple()) == datetime(2024, 3, 1).timestamp())
