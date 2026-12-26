# Holds the frame rate of a game on every card: measures at the start and while the game runs, and says how good and how large the picture may be.
#
#     q = quality.Governor(ctx, target=60, levels=4, name="mygame", size=(1920, 1080))
#     while running:
#         q.begin()
#         ...draw with settings q.level into a picture of q.scale times the size of the window...
#         q.end()
#         if q.changed: ...choose shadows, distance and sizes again...
#
#     q.level         0 (the simplest) to levels - 1
#     q.scale         width and height of the picture in parts of the window: moves quickly and often, in steps too small to see
#     q.probing       True at the start, while it looks for the level: a game can show its first picture or a menu for so long
#     q.changed       True in the one frame after which level or scale are new
#     q.card_ms, q.cpu_ms     what a frame costs now: the 85th of 100 times, so that single slow ones do not count but frequent ones do
#     q.slow          "card" or "processor" when the wanted rate is not reached, and why; "" otherwise
#
# The level is searched once, for about a second, and remembered for this card, this driver, `name`, `size` and `target`: the next start begins with it. After that
# only the scale moves; with free=True the level follows, too, when the scale alone has not been enough for some seconds.
# A program with its own clocks gives the times itself: Governor(None, ...) and q.add(card_ms, cpu_ms) once per frame. With card="name and version of the driver"
# the level is remembered, too.
# What a player has chosen is never replaced: level=2 is that level and no search, least=most=0.8 that scale. first=2 only says where the search begins.
#
# How it thinks: too slow is certain, enough time is a guess. A card with little to do lowers its clock, so its times look longer than they would be under load.
# Therefore the scale goes down at once when the budget is exceeded, up in small steps when there is much room, and now and then it tries one step although
# there seems to be little; when that fails it waits twice as long before the next try.

import hashlib, math, moderngl, os, time

_SHARE = 0.85                       # of the time between two pictures may be used: the rest is for the system and for surprises
_KEEP = 24                          # times that are looked at
_REST = 5                           # frames after a change whose times still belong to the old settings

class Governor:
    level: int
    scale: float = 1.0
    changed: bool = False
    probing: bool = True
    def __init__(self, ctx: moderngl.Context?, target: float = 60.0, levels: int = 4, *, name: str = "", size: (int, int) = (0, 0), least: float = 0.5, most: float = 1.0,
                 free: bool = False, level: int = -1, first: int = -1, card: str = "", share: float = _SHARE):
        if target <= 0 or levels < 1 or not (0.1 <= least <= most <= 4.0) or not (0.1 <= share <= 1.0):
            raise ValueError("Governor: target > 0, levels >= 1, 0.1 <= least <= most <= 4 and 0.1 <= share <= 1 are needed")
        self.target = target
        self.levels = levels
        self.budget = 1000.0 / target * share           # milliseconds
        self.free = free
        self._least = [least] * levels
        self._most = [most] * levels
        self._timer: moderngl.Timer? = None if ctx is None else ctx.timer()
        self._read = 0
        self._card: list[float] = []
        self._cpu: list[float] = []
        self._at = 0.0
        self._rest = _REST
        self._easy = 0                                  # frames in a row with much room
        self._calm = 0                                  # frames in a row without a change
        self._again = 300                               # frames until the next try
        self._trying = False
        self._full = 0                                  # frames in a row in which the scale alone was not enough (above 0) or not needed (below 0)
        self._way = 0                                   # the direction of the search
        self._seen: list[float] = [-1.0] * levels       # the time that a level took, with the full scale
        self._file = ""
        self.level = max(0, min(level if level >= 0 else first if first >= 0 else levels // 2, levels - 1))
        self.scale = most
        self._chosen = level >= 0
        if self._chosen or levels == 1: self.probing = False
        elif name and (ctx is not None or card): self._recall(card if ctx is None else ctx.info["GL_RENDERER"] + "|" + ctx.info["GL_VERSION"], name, size)
    # Other limits of the scale for one level, or for all
    def limits(self, least: float, most: float, level: int = -1):
        if not (0.1 <= least <= most <= 4.0): raise ValueError("limits: 0.1 <= least <= most <= 4 is needed")
        for i in range(self.levels):
            if level < 0 or i == level: self._least[i], self._most[i] = least, most
        self.scale = min(max(self.scale, self._least[self.level]), self._most[self.level])
    @property
    def card_ms(self) -> float: return _high(self._card)
    @property
    def cpu_ms(self) -> float: return _high(self._cpu)
    @property
    def slow(self) -> str:
        if self.card_ms > self.budget / _SHARE: return "card"
        return "processor" if self.cpu_ms > self.budget / _SHARE else ""
    # Around everything that a frame does, without waiting for the screen (the change of pictures)
    def begin(self):
        self._at = time.perf_counter()
        t = self._timer
        if t is not None: t.__enter__()
    def end(self):
        cpu = (time.perf_counter() - self._at) * 1000
        t = self._timer
        if t is None:
            self.add(0.0, cpu)
            return
        t.__exit__()
        ms = t.ms
        if t.results != self._read: self.add(ms, cpu)       # the card has finished one more frame
        else: self.changed = False
        self._read = t.results
    def __enter__(self) -> Governor:
        self.begin()
        return self
    def __exit__(self): self.end()
    # The times of one frame in milliseconds: of the card, and of the processor without waiting (0: not known)
    def add(self, card_ms: float, cpu_ms: float = 0.0):
        self.changed = False
        if not math.isfinite(card_ms) or not math.isfinite(cpu_ms) or card_ms < 0 or cpu_ms < 0: return
        if self._rest > 0:
            self._rest -= 1
            return
        _push(self._card, card_ms)
        _push(self._cpu, cpu_ms)
        self._calm += 1
        n = len(self._card)
        if self.probing:
            # far off is seen quickly
            if n >= 10 or (n >= 4 and min(self._card) > 1.5 * self.budget): self._search(self.card_ms)
            return
        slow = self.card_ms
        if (n >= 8 and slow > self.budget) or (n >= 3 and min(self._card[-3:]) > 1.25 * self.budget):
            if self._trying: self._again = min(self._again * 2, 7200)
            self._trying = False
            self._easy = 0
            want = max(self._least[self.level], self.scale * self._part(slow if n >= 8 else min(self._card[-3:])))
            if want < self.scale - 0.004: self._set(want)
            else:
                self._full = max(self._full, 0) + 1
                if self.free and not self._chosen and self._full > 3 * int(self.target) and self.level > 0: self._move(-1)
            return
        if self._trying and self._calm > 90: self._trying, self._again = False, max(self._again // 2, 300)      # it went well
        self._easy = self._easy + 1 if slow < 0.8 * self.budget else 0
        most = self._most[self.level]
        if n < _KEEP: return
        if self.scale < most:
            self._full = 0
            if self._easy >= 40: self._set(min(most, self.scale * min(1.06, self._part(slow))))
            elif self._calm > self._again:
                self._trying = True
                self._set(min(most, self.scale * 1.04), True)
        elif self.free and not self._chosen and self.level < self.levels - 1 and slow < 0.5 * self.budget and self.cpu_ms < 0.6 * self.budget:
            self._full = min(self._full, 0) - 1
            if self._full < -10 * int(self.target): self._move(1)
    # How much smaller or larger the picture has to be: three quarters of the time go with the number of its points, the rest does not
    def _part(self, ms: float) -> float: return math.sqrt(max(0.92 * self.budget / max(ms, 0.01) - 0.25, 0.1) / 0.75)
    def _set(self, scale: float, trying: bool = False):
        self.scale = scale
        self._fresh()
        self._trying = trying
    def _move(self, way: int):
        self.level += way
        self.scale = self._most[self.level] if way < 0 else max(self._least[self.level], min(self.scale, 0.8 * self._most[self.level]))
        self._full = 0
        self._fresh()
    def _fresh(self):
        self.changed = True
        self._card.clear()
        self._cpu.clear()
        self._rest = _REST
        self._easy = self._calm = 0
    # One step of the search for the level: up while there is much room, down while it is too slow
    def _search(self, ms: float):
        l = self.level
        self._seen[l] = ms
        # a smaller picture may help a level that is a little too slow
        fits = ms * (0.25 + 0.75 * (0.8 * self._most[l]) ** 2 / self._most[l] ** 2) <= self.budget
        if fits and l < self.levels - 1 and self._way >= 0 and ms < 0.6 * self.budget and self.cpu_ms < 0.7 * self.budget:
            self._way = 1
            self.level = l + 1
            self._fresh()
            return
        if not fits and l > 0:
            self.level = l - 1
            if self._way <= 0:
                self._way = -1
                self._fresh()
                return                      # it is not known yet whether that one is quick enough
        self.probing = False
        ms = self._seen[self.level]
        most = self._most[self.level]
        self.scale = most if ms < 0 or ms <= self.budget else max(self._least[self.level], most * min(1.0, self._part(ms)))
        self._fresh()
        self._note()
    # Search again, for example after a change of the settings or of the window
    def restart(self):
        self.probing = self.levels > 1 and not self._chosen
        self._way = 0
        for i in range(self.levels): self._seen[i] = -1.0
        self.scale = self._most[self.level]
        self._fresh()

    # ---- the result is kept in the cache of Cypra
    def _recall(self, card: str, name: str, size: (int, int)):
        key = f"{card}|{name}|{size[0]}x{size[1]}|{self.target}|{self.levels}"
        d = os.environ.get("CYPRA_CACHE", "")
        if not d:
            home = os.environ.get("LOCALAPPDATA", "")
            d = home + "/cypra" if home else os.path.expanduser("~") + "/.cache/cypra"
        self._file = f"{d}/quality/{hashlib.sha256(key.encode()).hexdigest()[:24]}.txt"
        try:
            with open(self._file) as f: v = f.read().split()
            level, scale = int(v[0]), float(v[1])
            if 0 <= level < self.levels:
                self.level = level
                self.scale = min(max(scale, self._least[level]), self._most[level])
                self.probing = False
        except Exception: pass
    def _note(self):
        if not self._file: return
        try:
            os.makedirs(os.path.dirname(self._file), exist_ok=True)
            with open(self._file, "w") as f: f.write(f"{self.level} {self.scale:.3f}\n")
        except Exception: self._file = ""           # nothing can be written there: it is measured again the next time
    # Forgets what was remembered
    def forget(self):
        try: os.remove(self._file)
        except Exception: pass

def _push(v: list[float], x: float):
    if len(v) == _KEEP: v.pop(0)
    v.append(x)
def _high(v: list[float]) -> float:
    if not v: return 0.0
    s = sorted(v)
    return s[min(len(s) * 85 // 100, len(s) - 1)]
