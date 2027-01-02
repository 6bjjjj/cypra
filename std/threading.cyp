# Several things at the same time, like Python's threading.
#
#     import threading
#     t = threading.Thread(target=work, args=(5,));  t.start();  t.join()
#     lock = threading.Lock()
#     with lock: total += 1
#
# As in Python, threads share all objects and only one of them runs at a time. Here one runs until it waits: for a lock, a queue, a
# sleep, another thread, or the network. So threads help to wait for many things, not to calculate faster; for that use `parallel for` or
# `spawn` of the language, or concurrent.futures.ProcessPoolExecutor. A thread that calculates without ever waiting does not let others run.
# When every thread waits for another one, RuntimeError says so.
# Threads that are not daemons are finished before the program ends. local() does not exist: use a dict with get_ident() as the key.

import _fibers

class ThreadError(RuntimeError): pass
class BrokenBarrierError(RuntimeError): pass
TIMEOUT_MAX = 4294967.0
struct _Missing: pass

_count = [0]
_all: dict[int, Thread] = {}            # by fiber
_main: list[Thread] = []
_ended = [False]
extern def cys_finish_threads(f: fn() -> None) at_exit

class Thread:
    name: str = ""
    daemon: bool = False
    _run: fn() -> None = _nothing
    _started: bool = False
    _alive: bool = False
    _fiber: int = -1
    _waiting: _fibers.Waiters = _fibers.Waiters()
    # Thread(target=f, args=(1, "a")), or a subclass with a method run()
    def __init__(self, group=None, target=None, name: str? = None, args=(), kwargs: Keywords = None, daemon: bool? = None, **_kw):
        given = name ?? ""
        self.name = given if given else _name_for(target)
        self.daemon = daemon ?? current_thread().daemon
        if target is not None:
            def call(): target(*args, **_kw)
            self._run = call
        else: self._run = lambda: None
        self._waiting = _fibers.Waiters()
    # What the thread does; subclasses may replace it.
    def run(self):
        f = self._run
        f()
    def start(self):
        if self._started: raise RuntimeError("threads can only be started once")
        self._started = True
        self._alive = True
        def body():
            self._fiber = _fibers.cys_fiber_now()
            _all[self._fiber] = self
            try: self.run()
            except SystemExit: pass
            except Exception as e: _report(self, e)
            self._alive = False
            _all.pop(self._fiber)
            self._waiting.wake_all()
        _before_end()
        _fibers.start(body, True)
    def join(self, timeout: float? = None):
        if not self._started: raise RuntimeError("cannot join thread before it is started")
        if self is current_thread(): raise RuntimeError("cannot join current thread")
        if self._alive: self._waiting.wait(timeout)
    def is_alive(self) -> bool: return self._alive
    @property
    def ident(self) -> int?: return self._fiber + 1 if self._started else None
    @property
    def native_id(self) -> int?: return self.ident
    def getName(self) -> str: return self.name
    def setName(self, name: str): self.name = name
    def isDaemon(self) -> bool: return self.daemon
    def setDaemon(self, daemonic: bool): self.daemon = daemonic
    def __repr__(self) -> str: return f"<{type(self)}({self.name}, {'started' + (' daemon' if self.daemon else '') + ' ' + str(self._fiber + 1) if self._alive else 'stopped' if self._started else 'initial'})>"
def _nothing(): pass
def _name_for(target) -> str:
    _count[0] += 1
    if target is None: return f"Thread-{_count[0]}"
    else:
        called = target.__name__
        return f"Thread-{_count[0]} ({called})" if called != "_partial_call" else f"Thread-{_count[0]}"    # (what functools.partial gives has no name)
struct ExceptHookArgs:
    exc_type: str
    exc_value: Exception
    thread: Thread
_hook: list[fn(ExceptHookArgs) -> None] = []
def _report(t: Thread, e: Exception):
    if _hook: _hook[0](ExceptHookArgs(type(e), e, t))
    else: eprint(f"Exception in thread {t.name}:\n{type(e)}: {e}")
# Threads that are still running when the main program has ended are finished first, daemons are not.
def _before_end():
    if _ended[0]: return
    _ended[0] = True
    _last.append(_finish)
    cys_finish_threads(_last[0])
_last: list[fn() -> None] = []
def _finish():
    while True:
        rest = [t for t in _all.values() if not t.daemon and t._alive]
        if not rest: return
        try: rest[0].join()
        except RuntimeError as e:
            eprint(f"{type(e)}: {e}")
            return

def main_thread() -> Thread:
    if not _main:
        t = _Main()
        _main.append(t)
    return _main[0]
class _Main(Thread):
    def __init__(self):
        self.name = "MainThread"
        self.daemon = False
        self._run = _nothing
        self._waiting = _fibers.Waiters()
        self._started = True
        self._alive = True
        self._fiber = 0
def current_thread() -> Thread: return _all.get(_fibers.cys_fiber_now()) ?? main_thread()
def currentThread() -> Thread: return current_thread()
def get_ident() -> int: return _fibers.cys_fiber_now() + 1
def get_native_id() -> int: return get_ident()
def enumerate() -> list[Thread]: return [main_thread()] + [t for t in _all.values() if t._alive]
def active_count() -> int: return len(enumerate())
def activeCount() -> int: return active_count()
def stack_size(size: int = 0) -> int: return 0

class Lock:
    _held: bool = False
    _waiting: _fibers.Waiters = _fibers.Waiters()
    def acquire(self, blocking: bool = True, timeout: float = -1.0) -> bool:
        if not self._held:
            self._held = True
            return True
        if not blocking: return False
        return self._waiting.wait(None if timeout < 0.0 else timeout)          # whoever wakes us hands the lock over
    def release(self):
        if not self._held: raise RuntimeError("release unlocked lock")
        if not self._waiting.wake_one(): self._held = False
    def locked(self) -> bool: return self._held
    def __enter__(self) -> bool: return self.acquire()
    def __exit__(self): self.release()
# The thread that holds it may take it again.
class RLock:
    _lock: Lock = Lock()
    _owner: int = -1
    _depth: int = 0
    def acquire(self, blocking: bool = True, timeout: float = -1.0) -> bool:
        me = _fibers.cys_fiber_now()
        if self._owner == me:
            self._depth += 1
            return True
        if not self._lock.acquire(blocking, timeout): return False
        self._owner = me
        self._depth = 1
        return True
    def release(self):
        if self._owner != _fibers.cys_fiber_now(): raise RuntimeError("cannot release un-acquired lock")
        self._depth -= 1
        if self._depth == 0:
            self._owner = -1
            self._lock.release()
    def __enter__(self) -> bool: return self.acquire()
    def __exit__(self): self.release()
class Semaphore:
    _value: int = 1
    _bound: int = -1
    _waiting: _fibers.Waiters = _fibers.Waiters()
    def __init__(self, value: int = 1):
        if value < 0: raise ValueError("semaphore initial value must be >= 0")
        self._value = value
    def acquire(self, blocking: bool = True, timeout: float? = None) -> bool:
        if self._value > 0:
            self._value -= 1
            return True
        return self._waiting.wait(timeout) if blocking else False
    def release(self, n: int = 1):
        if n < 1: raise ValueError("n must be one or more")
        for _ in range(n):
            if self._waiting.wake_one(): continue
            if self._bound >= 0 and self._value >= self._bound: raise ValueError("Semaphore released too many times")
            self._value += 1
    def __enter__(self) -> bool: return self.acquire()
    def __exit__(self): self.release()
class BoundedSemaphore(Semaphore):
    def __init__(self, value: int = 1):
        super().__init__(value)
        self._bound = value
class Event:
    _flag: bool = False
    _waiting: _fibers.Waiters = _fibers.Waiters()
    def is_set(self) -> bool: return self._flag
    def set(self):
        self._flag = True
        self._waiting.wake_all()
    def clear(self): self._flag = False
    def wait(self, timeout: float? = None) -> bool: return True if self._flag else self._waiting.wait(timeout)
class Condition:
    _lock: RLock
    _waiting: _fibers.Waiters = _fibers.Waiters()
    def __init__(self, lock=None):
        if isinstance(lock, RLock): self._lock = lock
        elif isinstance(lock, Lock): self._lock = RLock(lock)
        else: self._lock = RLock()
    def acquire(self, blocking: bool = True, timeout: float = -1.0) -> bool: return self._lock.acquire(blocking, timeout)
    def release(self): self._lock.release()
    def __enter__(self) -> bool: return self._lock.acquire()
    def __exit__(self): self._lock.release()
    def wait(self, timeout: float? = None) -> bool:
        if self._lock._owner != _fibers.cys_fiber_now(): raise RuntimeError("cannot wait on un-acquired lock")
        depth = self._lock._depth
        self._lock._depth = 1
        self._lock.release()
        try: return self._waiting.wait(timeout)
        finally:
            self._lock.acquire()
            self._lock._depth = depth
    def wait_for(self, predicate: fn() -> bool, timeout: float? = None) -> bool:
        end = _fibers.cys_time_mono() + (timeout ?? 0.0)
        while not predicate():
            left = end - _fibers.cys_time_mono()
            if timeout is not None and left <= 0.0: return predicate()
            self.wait(None if timeout is None else left)
        return True
    def notify(self, n: int = 1):
        if self._lock._owner != _fibers.cys_fiber_now(): raise RuntimeError("cannot notify on un-acquired lock")
        for _ in range(n):
            if not self._waiting.wake_one(): return
    def notify_all(self): self.notify(len(self._waiting))
    def notifyAll(self): self.notify_all()
class Barrier:
    parties: int
    _action: (fn() -> None)? = None
    n_waiting: int = 0
    broken: bool = False
    _turn: _fibers.Waiters = _fibers.Waiters()
    def __init__(self, parties: int, action: (fn() -> None)? = None, timeout: float? = None):
        if parties < 1: raise ValueError("parties must be > 0")
        self.parties = parties
        self._action = action
    def wait(self, timeout: float? = None) -> int:
        if self.broken: raise BrokenBarrierError("")
        i = self.n_waiting
        self.n_waiting += 1
        if self.n_waiting == self.parties:
            f = self._action
            if f is not None: f()
            self.n_waiting = 0
            self._turn.wake_all()
        elif not self._turn.wait(timeout):
            self.abort()
            raise BrokenBarrierError("")
        elif self.broken: raise BrokenBarrierError("")
        return i
    def abort(self):
        self.broken = True
        self.n_waiting = 0
        self._turn.wake_all()
    def reset(self):
        self.broken = False
        self.n_waiting = 0
# Calls a function after some seconds, unless cancel() comes first
class Timer(Thread):
    interval: float
    finished: Event = Event()
    _f: fn() -> None
    def __init__(self, interval: float, function, args=(), kwargs: Keywords = None, **_kw):
        super().__init__()
        self.interval = interval
        self.finished = Event()
        def call(): function(*args, **_kw)
        self._f = call
    def cancel(self): self.finished.set()
    def run(self):
        if self.finished.wait(self.interval): return
        f = self._f
        f()
        self.finished.set()
