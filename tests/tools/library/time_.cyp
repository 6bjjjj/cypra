import datetime, sys, time
from datetime import timedelta
def one(f: list[str]) -> str:
    if f[0] == "S": return datetime.datetime.fromisoformat(f[1]).strftime(f[2])
    if f[0] == "U": return time.strftime(f[2], datetime.datetime.fromisoformat(f[1]).timetuple())
    if f[0] == "P":
        try:
            t = time.strptime(f[1], f[2])
            s = " ".join(str(v) for v in t)
        except ValueError as e: s = str(e)
        d = datetime.datetime.strptime(f[1], f[2])
        return f"{d!r} {d} {s}"
    if f[0] == "I":
        if f[2] == "d": return repr(datetime.date.fromisoformat(f[1]))
        if f[2] == "t": return repr(datetime.time.fromisoformat(f[1]))
        d = datetime.datetime.fromisoformat(f[1])
        return f"{d!r} {d.isoformat()} {d}"
    if f[0] == "A":
        d = datetime.datetime.fromisoformat(f[1])
        e = d + timedelta(seconds=int(f[2]), microseconds=int(f[3]))
        return f"{e} {e - d} {e > d} {e.weekday()} {e.isocalendar()[1]} {e.strftime("%j")} {e.date().toordinal()}"
    if f[0] == "T":
        t = timedelta(days=int(f[1]), seconds=int(f[2]), microseconds=int(f[3]))
        n = int(f[4])
        return f"{t} {t!r} {-t} {abs(t)} {t * n} {t.total_seconds()} {t // n} {t / n} {t % timedelta(hours=7)} {t // timedelta(minutes=13)} {t < timedelta(0)}"
    a, b = datetime.datetime.fromisoformat(f[1]), datetime.datetime.fromisoformat(f[2])
    return f"{a - b} {a < b} {a == b} {(a - b).days} {(a - b).seconds} {(a - b).microseconds} {a.date() - b.date()} {max(a, b)}"
for line in open(sys.argv[1], encoding="utf-8"):
    f = line.rstrip("\n").split("\t")
    try: r = one(f)
    except ValueError as e: r = f"ValueError {e}"
    except OverflowError as e: r = f"OverflowError {e}"
    except ZeroDivisionError as e: r = f"ZeroDivisionError {e}"
    print(r.replace("\n", "|"))
