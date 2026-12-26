import calendar, colorsys
print(calendar.isleap(2024), calendar.isleap(1900), calendar.leapdays(2000, 2025), calendar.monthrange(2024, 2)[1], calendar.weekday(2024, 12, 24), calendar.month_name[1], calendar.day_abbr[0], list(calendar.month_abbr)[:3])
print(calendar.month(2024, 2))
print(calendar.monthcalendar(2026, 12))
print(calendar.calendar(2025))
print(calendar.TextCalendar(calendar.SUNDAY).formatmonth(2025, 3, 3, 2), calendar.timegm((2024, 1, 2, 3, 4, 5)), calendar.weekheader(3))
calendar.setfirstweekday(6)
calendar.prmonth(2023, 7)
print(calendar.firstweekday())
try: calendar.monthrange(2024, 13)
except ValueError as e: print(e)
for c in [(0.2, 0.4, 0.4), (1.0, 0.0, 0.0), (0.0, 0.0, 0.0), (0.9, 0.3, 0.5), (0.1, 0.9, 0.2)]:
    print(colorsys.rgb_to_hsv(*c), colorsys.rgb_to_hls(*c), colorsys.rgb_to_yiq(*c), colorsys.hsv_to_rgb(*c), colorsys.hls_to_rgb(*c), colorsys.yiq_to_rgb(*c))
