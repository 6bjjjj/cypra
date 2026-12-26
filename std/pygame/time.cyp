# pygame.time: clocks and pauses.
#
#     clock = pygame.time.Clock()
#     while running:
#         dt = clock.tick(60) / 1000            # waits until 1/60 s have passed since the last time
#
# tick() keeps the rate exactly (Python's version rounds the pause to milliseconds, so that 60 becomes 62.5). It gives whole milliseconds; clock.dt is the time
# of the last frame in seconds without rounding.

import pygame._window as _w
from pygame._window import state, Event, Timer, cyw_now, cyw_wait_until

# Milliseconds since the program has started
def get_ticks() -> int: return (cyw_now() - state.start) // 1_000_000
def _pause(milliseconds: int, spin: bool) -> int:
    t = cyw_now()
    cyw_wait_until(t + max(milliseconds, 0) * 1_000_000, spin)
    return (cyw_now() - t) // 1_000_000
def wait(milliseconds: int) -> int: return _pause(milliseconds, False)
def delay(milliseconds: int) -> int: return _pause(milliseconds, True)
# Posts an event (or one with this number) again and again; 0 stops it
def set_timer(event, millis: int, loops: int = 0):
    if isinstance(event, int): e = Event(event)
    else: e = event
    state.timers = [t for t in state.timers if t.event.type != e.type]
    if millis > 0: state.timers.append(Timer(e, cyw_now() + millis * 1_000_000, millis * 1_000_000, loops if loops > 0 else -1))

class Clock:
    _last: int = cyw_now()
    _due: int = 0
    _time: int = 0                  # ns of the last frame
    _raw: int = 0                   # without the pause
    _ms: int = 0
    _rest: int = 0                  # what the whole milliseconds have left out
    _times: list[int] = []
    dt: float = 0.0
    def _tick(self, framerate: float, spin: bool) -> int:
        now = cyw_now()
        self._raw = now - self._last
        if framerate > 0:
            step = int(1e9 / framerate)
            due = self._due + step
            if due < now - step or due > now + step: due = self._last + step        # too late, or another rate: count from here
            cyw_wait_until(due, spin)
            self._due = due
            now = cyw_now()
        self._time = now - self._last
        self._last = now
        self.dt = self._time / 1e9
        self._ms = (self._time + self._rest) // 1_000_000
        self._rest = (self._time + self._rest) % 1_000_000
        self._times.append(self._time)
        if len(self._times) > 10: self._times.pop(0)
        return self._ms
    def tick(self, framerate: float = 0) -> int: return self._tick(framerate, False)
    def tick_busy_loop(self, framerate: float = 0) -> int: return self._tick(framerate, True)
    def get_time(self) -> int: return self._ms
    def get_rawtime(self) -> int: return self._raw // 1_000_000
    # Frames per second, the average of the last ten
    def get_fps(self) -> float: return len(self._times) * 1e9 / max(sum(self._times), 1) if self._times else 0.0
