# The names of the time zone of this computer, as the system has them; the runner asks CPython on the same computer
import time, datetime
print(time.tzname, time.daylight, time.timezone, time.altzone)
for t in [time.localtime(0), time.gmtime(0), datetime.datetime(2024, 7, 1).timetuple(), time.struct_time((2024, 1, 1, 0, 0, 0, 0, 1, 0)), time.struct_time((2024, 7, 1, 0, 0, 0, 0, 183, 1)), time.strptime("2024", "%Y")]:
    print(time.strftime("%z|%Z", t), t.tm_isdst, t.tm_zone, t.tm_gmtoff or 0)
d = datetime.datetime(2024, 7, 1, 12).astimezone()
print(d.tzname(), repr(d.tzinfo), d.strftime("%Z %z"), datetime.datetime(2024, 1, 1).astimezone().tzname(), datetime.datetime.now(datetime.timezone.utc).astimezone().tzname())
for z in [time.tzname[0], time.tzname[1], "UTC", "gmt", time.tzname[0].lower(), "none"]:
    try: print(time.strptime(z + " 5", "%Z %d").tm_isdst, datetime.datetime.strptime("+0200 " + z, "%z %Z").tzinfo)
    except ValueError as e: print("ValueError")
