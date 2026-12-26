import time

test "clocks":
    a, m, n = time.time(), time.monotonic(), time.perf_counter_ns()
    time.sleep(0.05)
    assert 0.04 < time.time() - a < 5 and 0.049 < time.monotonic() - m < 5 and time.perf_counter_ns() - n > 49_000_000 and time.time_ns() // 10 ** 9 >= int(a)
    failed = False
    try: time.sleep(-1)
    except ValueError: failed = True
    assert failed

test "broken-down times":
    g = time.gmtime(86400 * 59 + 3661.5)
    assert (g.tm_year, g.tm_mon, g.tm_mday, g.tm_hour, g.tm_min, g.tm_sec, g.tm_wday, g.tm_yday, g.tm_isdst) == (1970, 3, 1, 1, 1, 1, 6, 60, 0)
    assert time.strftime("%Y-%m-%d %H:%M", g) == "1970-03-01 01:01" and time.asctime(g) == "Sun Mar  1 01:01:01 1970"
    now = 1_700_000_000.0
    assert time.mktime(time.localtime(now)) == now and time.localtime(now).tm_isdst in [0, 1] and time.ctime(now).endswith("2023")
    p = time.strptime("2024-12-31", "%Y-%m-%d")
    assert p.tm_yday == 366 and p.tm_isdst == -1 and len(time.strftime("%H:%M:%S")) == 8
