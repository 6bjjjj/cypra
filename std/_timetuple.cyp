# The type of time.gmtime() and datetime.timetuple(): the modules time and datetime have it in common.

struct struct_time:
    tm_year: int
    tm_mon: int             # 1-12
    tm_mday: int
    tm_hour: int
    tm_min: int
    tm_sec: int
    tm_wday: int            # Monday is 0
    tm_yday: int            # 1-366
    tm_isdst: int           # 1 daylight saving time, 0 standard time, -1 unknown
    tm_zone: str? = None    # the name of the time zone, None: nobody has said
    tm_gmtoff: int = 0      # its seconds east of UTC (CPython has None here for a time without a zone; an int can be calculated with)
    # From nine numbers, or with the zone, as fields or as one tuple of 9 to 11: time.struct_time((2024, 1, 31, 12, 0, 0, 2, 31, 0, "UTC", 0))
    def __init__(self, tm_year, tm_mon: int = 0, tm_mday: int = 0, tm_hour: int = 0, tm_min: int = 0, tm_sec: int = 0, tm_wday: int = 0, tm_yday: int = 0, tm_isdst: int = -1, tm_zone: str? = None, tm_gmtoff: int? = None):
        self.tm_zone, self.tm_gmtoff = tm_zone, tm_gmtoff ?? 0
        if isinstance(tm_year, int): self._set([tm_year, tm_mon, tm_mday, tm_hour, tm_min, tm_sec, tm_wday, tm_yday, tm_isdst])
        else:
            v: list[int] = []
            k = 0
            for x in tm_year:
                if k < 9: v.append(int(x))
                elif k == 9: self.tm_zone = None if x is None else str(x)
                elif k == 10: self.tm_gmtoff = 0 if x is None else int(x)
                k += 1
            if k < 9 or k > 11: raise TypeError(f"time.struct_time() takes an at {'least 9' if k < 9 else 'most 11'}-sequence ({k}-sequence given)")
            self._set(v)
    def _set(self, v: list[int]): self.tm_year, self.tm_mon, self.tm_mday, self.tm_hour, self.tm_min, self.tm_sec, self.tm_wday, self.tm_yday, self.tm_isdst = v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8]
    def _all(self) -> list[int]: return [self.tm_year, self.tm_mon, self.tm_mday, self.tm_hour, self.tm_min, self.tm_sec, self.tm_wday, self.tm_yday, self.tm_isdst]
    def __getitem__(self, i):
        if isinstance(i, slice):
            a, step, n = i._places(9)
            return tuple([self._all()[a + k * step] for k in range(n)])
        else: return self._all()[i]
    def __len__(self) -> int: return 9
    def __iter__(self) -> list[int]: return self._all()
    def __eq__(self, o: struct_time) -> bool: return self._all() == o._all()
    def __lt__(self, o: struct_time) -> bool: return self._all() < o._all()
    def __repr__(self) -> str: return f"time.struct_time(tm_year={self.tm_year}, tm_mon={self.tm_mon}, tm_mday={self.tm_mday}, tm_hour={self.tm_hour}, tm_min={self.tm_min}, tm_sec={self.tm_sec}, tm_wday={self.tm_wday}, tm_yday={self.tm_yday}, tm_isdst={self.tm_isdst})"
