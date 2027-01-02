# Which of several fibers runs next, for the modules threading, queue, concurrent.futures and asyncio.
#
# A fiber is a function with a stack of its own (runtime/fiber.c). One runs until it waits for something: another fiber, a time or a
# socket. So nobody sees an object that another one is just changing, and the order of things is the same in every run.

import heapq as _heapq
from collections import deque as _deque

extern def cys_fiber_new(f: fn() -> None) -> int threadsafe
extern def cys_fiber_now() -> int threadsafe
extern def cys_fiber_switch(to: int) threadsafe
extern def cys_fiber_finish(next: int) threadsafe
extern def cys_fiber_hooks(wait: fn(int, bool, float) -> int, sleep: fn(float) -> None) threadsafe
extern def cys_fiber_poll(sockets: list[int], writes: list[u8], seconds: float) -> list[u8] threadsafe
extern def cys_time_mono() -> float threadsafe
extern def cys_signal_waits() -> bool threadsafe
extern def cys_signal_answer() threadsafe
extern def cys_signal_take() -> bool threadsafe
extern def cys_signal_functions() -> bool threadsafe

# One wait of a fiber. Whatever ends it first counts: wake() or the time.
class Wait:
    fiber: int
    over: bool = False
    woken: bool = False

_ready = _deque[int]()                              # fibers that can go on, in the order in which they became so
_timers: list[(float, int, Wait)] = []              # a heap: when, number for equal times
_sockets: list[(int, bool, Wait)] = []
_count = [0]                                        # of the timers so far
_hooks: list[fn(int, bool, float) -> int] = []
_sleep_hook: list[fn(float) -> None] = []

# Raised where a fiber waits when its task is cancelled; `except Exception` does not catch it.
class CancelledError(BaseException): pass
_cancelled: set[int] = set()                        # fibers that have to raise it when they go on
_waits: dict[int, Wait] = {}                        # what every fiber waits for
# Makes a fiber raise CancelledError at the place where it waits, or the next time that it waits
def cancel(fiber: int):
    _cancelled.add(fiber)
    w = _waits.get(fiber)
    if w is not None and not w.over and not w.woken:
        w.over = True
        _ready.append(fiber)
def _at(when: float, w: Wait):
    _count[0] += 1
    _heapq.heappush(_timers, (when, _count[0], w))
# Starts a fiber. It runs at once until it waits for the first time (first=True), or when its turn comes.
def start(run: fn() -> None, first: bool) -> int:
    if not _hooks:
        _hooks.append(_wait_socket)
        _sleep_hook.append(sleep)
        cys_fiber_hooks(_hooks[0], _sleep_hook[0])
    def body():
        me = cys_fiber_now()
        run()
        _cancelled.discard(me)
        if me in _waits: del _waits[me]
        cys_fiber_finish(_next())
    id = cys_fiber_new(body)
    if first:
        _ready.appendleft(cys_fiber_now())
        cys_fiber_switch(id)
    else: _ready.append(id)
    return id
# Waits until wake(w), or for at most `seconds`. True when it was woken.
def wait(w: Wait, seconds: float? = None) -> bool:
    if w.woken: return True
    me = w.fiber
    if me not in _cancelled:
        if seconds is not None: _at(cys_time_mono() + max(seconds, 0.0), w)
        _waits[me] = w
        while True:
            _switch()
            if w.over or w.woken: break
            if me == 0 and cys_signal_waits():
                done = False
                try:
                    _answer()          # raises, or a function for the signal has run, which may have waited itself
                    done = True
                finally:
                    if not done: w.over = True
                _waits[me] = w
                if w.over or w.woken: break
        w.over = True
    if me in _cancelled:
        _cancelled.remove(me)
        w.over = True
        raise CancelledError()
    return w.woken
# Ctrl+C and other signals are a matter of the main thread, which is fiber 0. While asyncio.run() is at work Ctrl+C cancels its coroutine, as in Python, and run() raises
# KeyboardInterrupt when that has ended.
_cancels = [False]
_interrupted = [False]
def interrupt_cancels(on: bool) -> bool:
    old = _interrupted[0]
    _cancels[0], _interrupted[0] = on, False
    return old
def _answer():
    if _cancels[0] and cys_signal_take():
        _interrupted[0] = True
        raise CancelledError()
    cys_signal_answer()
def new_wait() -> Wait: return Wait(cys_fiber_now())
def wake(w: Wait) -> bool:
    if w.over or w.woken: return False
    w.woken = True
    _ready.append(w.fiber)
    return True
def sleep(seconds: float):
    if seconds < 0.0: raise ValueError("sleep length must be non-negative")
    wait(new_wait(), seconds)
# Lets everybody else who is ready run first
def pause():
    me = cys_fiber_now()
    _ready.append(me)
    _switch()
    if me == 0 and cys_signal_waits(): _answer()
    if me in _cancelled:
        _cancelled.remove(me)
        raise CancelledError()
def _switch():
    id = _next()
    if id != cys_fiber_now(): cys_fiber_switch(id)
def _wait_socket(s: int, write: bool, seconds: float) -> int:
    w = new_wait()
    _sockets.append((s, write, w))
    ok = wait(w, None if seconds < 0.0 else seconds)
    return 1 if ok else 0
# The next fiber that can run. When there is none the thread sleeps until a time has come or a socket is ready.
def _next() -> int:
    while True:
        if _timers or _sockets: _look(0.0 if _ready else -1.0)
        if cys_signal_waits(): return 0
        if _ready: return _ready.popleft()
        if not _timers and not _sockets:
            if not cys_signal_functions(): raise RuntimeError("deadlock: every thread waits for another one")
            cys_fiber_poll([], [], 3600.0)      # until a signal comes
_turns = [0]
def _look(seconds: float):
    # with others ready, sockets are asked only now and then
    if seconds == 0.0 and _sockets:
        _turns[0] += 1
        if _turns[0] % 16 != 0 and not _timers: return
    now = cys_time_mono()
    left = seconds
    while _timers and (_timers[0][2].over or _timers[0][2].woken): _heapq.heappop(_timers)
    if seconds < 0.0 and _timers: left = max(_timers[0][0] - now, 0.0)
    if _sockets:
        found = cys_fiber_poll([s for s, _, _ in _sockets], [u8(1 if w else 0) for _, w, _ in _sockets], left)
        stay: list[(int, bool, Wait)] = []
        for i, (s, write, w) in enumerate(_sockets):
            if found[i] != 0: wake(w)
            elif not w.over and not w.woken: stay.append((s, write, w))
        _sockets.clear()
        _sockets.extend(stay)
    elif left > 0.0: cys_fiber_poll([], [], left)
    now = cys_time_mono()
    while _timers and _timers[0][0] <= now:
        _, _, w = _heapq.heappop(_timers)
        if not w.over and not w.woken:
            w.over = True
            _ready.append(w.fiber)

# The fibers of main() and others that wait for one event
class Waiters:
    _all: list[Wait] = []
    def __len__(self) -> int: return len([w for w in self._all if not w.over and not w.woken])
    def wait(self, seconds: float? = None) -> bool:
        w = new_wait()
        self._all.append(w)
        ok = False
        try: ok = wait(w, seconds)
        finally:
            if not ok: self._all = [x for x in self._all if x is not w]
        return ok
    def wake_one(self) -> bool:
        while self._all:
            if wake(self._all.pop(0)): return True
        return False
    def wake_all(self):
        all = self._all.copy()
        self._all.clear()
        for w in all: wake(w)
