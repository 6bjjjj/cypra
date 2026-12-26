import datetime as D, os, re, sys
# the formats that people write, and every letter alone
FMT = ["%Y-%m-%d", "%d/%m/%y", "%H:%M:%S", "%H:%M:%S.%f", "%I:%M %p", "%j %Y", "%a %d %b %Y", "%A, %B %d, %Y", "%Y%m%d%H%M%S", "%y", "%Y-%m-%dT%H:%M:%S%z", "%%", "%U %w %Y", "%W %u %Y", "%Y %U %a", "%W %A %y", "%G-W%V-%u", "%G %V %a", "%c", "%x %X", "%d.%m. %Y",
       " %Y  %m", "%B", "%z", "%Z", "%H%%%M", "%z %Z", "%d%m%Y", "%j%Y", "%m%d", "%H%M%S%f", "it's %Y", "%Y\u00a0%m"]
ONLY = FMT + ["%e", "%D", "%F", "%T", "%R", "%C", "%h", "%n%t", "%-d", "%G %g", "%Q", "text", "é %Y", "%", "%r", "%k", "%l", "%P", "%s", "%V", "%:z", "%::z", "%é"]
def flagged(R):
    """%[flags][width][E or O]letter; not with f, z and Z, which Python replaces by itself"""
    return "%" + "".join(R.choice("_-0^#") for _ in range(R.choice([0, 0, 1, 1, 2]))) + R.choice(["", "", "", "3", "5", "12", "05"]) + R.choice(["", "", "", "E", "O"]) + R.choice("aAbBcCdDeFgGhHIjklmMnpPrRsStTuUVwWxXyYQN%")
def date(R): return D.datetime(R.choice([1000, 1899, 1970, 1999, 2000, 2024, 2025, 9999, R.randint(1000, 9999)]), R.randint(1, 12), R.randint(1, 28), R.randint(0, 23), R.randint(0, 59), R.randint(0, 59), R.choice([0, 0, 1, 100, 999999, R.randint(0, 999999)]))
def broken(R, s):
    for _ in range(R.choice([0, 0, 1, 1, 2])):
        i = R.randint(0, len(s)); r = R.randint(0, 5)
        s = s[:i] if r == 0 else s[:i] + R.choice(["0", "1", "9", " ", "  ", "-", ":", "+", "x", "Z", ".", "٣", "/", "AM", "pm"]) + s[i:] if r <= 2 else s[:i] + s[i + 1:] if r == 3 else s.swapcase() if r == 4 else s.replace("0", "", 1)
    return s
def fmt_for(R): return "".join(R.choice([R.choice(ONLY), flagged(R), flagged(R)]) + R.choice(["", " ", "|"]) for _ in range(R.randint(1, 3)))
def cases(R, n):
    for _ in range(n):
        d = date(R); k = R.choice("SSSPPPPPPIIIATDdtU")
        if k in "SU": yield f"{k}\t{d.isoformat()}\t{fmt_for(R)}"
        elif k == "P":
            f = R.choice(FMT); g = R.choice(FMT)
            if R.random() < .3 and not (set(f[1:]) & set(g) & set("aAbBcdfGHIjmMpSuUVwWxXyYzZ")) and "%c" not in f + g and "%x" not in f + g: f += R.choice([" ", "", "T", "   "]) + g
            try: s = d.replace(tzinfo=D.timezone(D.timedelta(minutes=R.randint(-1439, 1439))) if "%z" in f.lower() else None).strftime(f)
            except Exception: s = "x"
            if "%Z" in f: s = s.split(" UTC")[0] + " " + R.choice(["UTC", "gmt", "utc", "Utc", "X"])
            yield f"P\t{broken(R, s)}\t{f}"
        elif k == "I":
            s = R.choice([d.isoformat(), d.isoformat(" "), d.date().isoformat(), d.isoformat(timespec="minutes"), d.strftime("%Y%m%dT%H%M%S"), d.strftime("%G-W%V-%u") if os.name != "nt" else "x", d.isoformat() + R.choice(["Z", "+01:00", "-0530", "+01:02:03", "+01:02:03.000004", "+24:00", "-00:00"]), d.strftime("%Y-%m-%dT%H"), d.strftime("%Y-%m-%d %H:%M:%S,%f")])
            yield f"I\t{broken(R, s)}\t{R.choice('dDt')}"
        elif k == "A": yield f"A\t{d.isoformat()}\t{R.choice([0, 1, -1, 86399, -86400, R.randint(-10**6, 10**6), R.randint(-10**10, 10**10)])}\t{R.randint(-10**6, 10**6)}"
        elif k == "T": yield f"T\t{R.randint(-10**5, 10**5)}\t{R.randint(-10**6, 10**6)}\t{R.randint(-10**7, 10**7)}\t{R.choice([1, 2, 3, 7, -5, 0, 60])}"
        else: yield f"D\t{d.isoformat()}\t{date(R).isoformat()}"
def known(case, x, y):
    f = case.split("\t")
    if f[0] in "SU" and os.name == "nt": return "strftime has the letters of Linux on every system; the library of Windows refuses some of them, and pads others in another way"
    if f[0] == "P" and x.startswith("ValueError time data") and "stray %" in y and sys.version_info < (3, 14): return "3.14 has another message for a % at the end"
    if f[0] == "I" and "Invalid isoformat" in y and re.fullmatch(r"(\d{8}[Tt ]\d?|\d{5}-\d\d|\d{3}-\d\d|\d{7,8}|\d{4}-W\d\d-\d\d|.*:[+-][\d:.]+)", f[1]): return "CPython 3.12 reads over a wrong length or sign in some texts"
    if f[0] in "SU" and "%%:z" in f[2]: return "%:z behind a % with a width"
    if f[0] == "I" and "Invalid isoformat" in y and (re.fullmatch(r"\D*(\d{4}-?(W\d\d-?\d|\d\d-?\d\d)?.)?\d\d(:?\d\d)?[.,]\d+.*", f[1]) or f[2] == "d" and len(f[1]) != 10 and "T" in f[1]):
        return "CPython 3.12 reads a fraction behind the hour or the minute, and a date with something behind it"
    if f[0] == "I" and "Invalid isoformat" in y and re.search(r"[.,]\d{6,}[^\d]+", f[1]): return "CPython 3.12 reads over anything behind six digits of a fraction"
    if f[0] == "P" and "does not match" in x and re.search(r"%[HcXT]", f[2]) and re.search(r" \d", f[1]) and sys.version_info < (3, 14): return "3.14 takes a blank and a digit for %H, as for %d"
    if f[0] == "T" and x.startswith("ZeroDivisionError") and y.startswith("ZeroDivisionError"): return "another text of the error"
    if f[0] in "AI" and "Error" in x and "Error" in y and x.split(" ")[0] == y.split(" ")[0]: return "another text of the error"
