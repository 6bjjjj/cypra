# Functions that run at the same time and give their results later, like Python's concurrent.futures.
#
#     from concurrent.futures import ThreadPoolExecutor, ProcessPoolExecutor, as_completed
#     with ThreadPoolExecutor(max_workers=8) as pool:
#         pages = list(pool.map(download, urls))
#         futures = [pool.submit(download, u) for u in urls]
#         for f in as_completed(futures): print(f.result())
#     with ProcessPoolExecutor() as pool: print(list(pool.map(is_prime, numbers)))        # on all cores
#
# The threads of a ThreadPoolExecutor take turns, see the module threading: they are for waiting (network, sleep, queues). A
# ProcessPoolExecutor uses all cores: the arguments and results are copied as between processes, and the compiler checks that the function
# changes nothing that others use. A function without a result gives None.

import _fibers, os as _os

FIRST_COMPLETED = "FIRST_COMPLETED"
FIRST_EXCEPTION = "FIRST_EXCEPTION"
ALL_COMPLETED = "ALL_COMPLETED"
class Error(Exception): pass
class CancelledError(Error): pass
class InvalidStateError(Error): pass
class BrokenExecutor(RuntimeError): pass
type TimeoutError = _TimeoutError

struct _Missing: pass
_finished = [0]

class Future[T]:
    _state: str = "PENDING"
    _value: list[T] = []            # one element when there is a result
    _error: BaseException? = None
    _order: int = 0                 # when it finished, among all others
    _waiting: _fibers.Waiters = _fibers.Waiters()
    _watchers: list[_fibers.Waiters] = []
    _callbacks: list[fn(Future[T]) -> None] = []
    def _end(self, state: str):
        self._state = state
        _finished[0] += 1
        self._order = _finished[0]
        self._waiting.wake_all()
        for w in self._watchers: w.wake_all()
        todo = self._callbacks.copy()
        self._callbacks.clear()
        for f in todo: f(self)
    def set_result(self, result: T):
        if self.done(): raise InvalidStateError(f"{self._state}: {self!r}")
        self._value = [result]
        self._end("FINISHED")
    def set_exception(self, exception: BaseException):
        if self.done(): raise InvalidStateError(f"{self._state}: {self!r}")
        self._error = exception
        self._end("FINISHED")
    def set_running_or_notify_cancel(self) -> bool:
        if self._state == "CANCELLED": return False
        self._state = "RUNNING"
        return True
    def _wait(self, timeout: float? = None):
        if self.done(): return
        if not self._waiting.wait(timeout): raise TimeoutError()
    def result(self, timeout: float? = None) -> T:
        self._wait(timeout)
        if self._state == "CANCELLED": raise CancelledError()
        e = self._error
        if e is not None: raise e
        return self._value[0]
    def exception(self, timeout: float? = None) -> BaseException?:
        self._wait(timeout)
        if self._state == "CANCELLED": raise CancelledError()
        return self._error
    # Works as long as the function has not started
    def cancel(self) -> bool:
        if self._state == "CANCELLED": return True
        if self._state != "PENDING": return False
        self._end("CANCELLED")
        return True
    def cancelled(self) -> bool: return self._state == "CANCELLED"
    def running(self) -> bool: return self._state == "RUNNING"
    def done(self) -> bool: return self._state == "FINISHED" or self._state == "CANCELLED"
    def add_done_callback(self, fn: fn(Future[T]) -> None):
        if self.done(): fn(self)
        else: self._callbacks.append(fn)
    def __repr__(self) -> str: return f"<Future at 0x{id(self):x} state={self._state.lower()}>"
class Executor:
    def __enter__(self): return self
    def shutdown(self, wait: bool = True, cancel_futures: bool = False): pass
    def __exit__(self): self.shutdown()

class ThreadPoolExecutor:
    _most: int
    _busy: int = 0
    _closed: bool = False
    _jobs: list[fn() -> None] = []
    _idle: _fibers.Waiters = _fibers.Waiters()
    _cancels: list[fn() -> bool] = []
    def __init__(self, max_workers: int? = None, thread_name_prefix: str = "", initializer: (fn() -> None)? = None):
        self._most = max_workers ?? min(32, (_os.cpu_count() ?? 1) + 4)
        if self._most <= 0: raise ValueError("max_workers must be greater than 0")
        if initializer is not None: initializer()
    def submit(self, fn, *args, **kwargs):
        if self._closed: raise RuntimeError("cannot schedule new futures after shutdown")
        if __gives_value(fn(*args, **kwargs)):
            f = Future()
            def job():
                if not f.set_running_or_notify_cancel(): return
                try: f.set_result(fn(*args, **kwargs))
                except BaseException as e: f.set_exception(e)
            self._add(job)
            self._cancels.append(lambda: f.cancel())
            return f
        else:
            g = Future[str?]()
            def work():
                if not g.set_running_or_notify_cancel(): return
                try:
                    fn(*args, **kwargs)
                    g.set_result(None)
                except BaseException as e: g.set_exception(e)
            self._add(work)
            self._cancels.append(lambda: g.cancel())
            return g
    def _add(self, job: fn() -> None):
        self._jobs.append(job)
        if self._busy < self._most:
            self._busy += 1
            _fibers.start(lambda: self._work(), True)
    def _work(self):
        while self._jobs:
            job = self._jobs.pop(0)
            job()
        self._busy -= 1
        if self._busy == 0: self._idle.wake_all()
    # f(x) for every x, or f(x, y) for the elements of two iterables; the results in this order
    def map(self, fn, a, b=_Missing(), c=_Missing(), timeout: float? = None, chunksize: int = 1):
        if isinstance(b, _Missing): return _results([self.submit(fn, x) for x in a], timeout)
        elif isinstance(c, _Missing): return _results([self.submit(fn, x, y) for x, y in zip(a, b)], timeout)
        else: return _results([self.submit(fn, x, y, z) for x, y, z in zip(a, b, c)], timeout)
    def shutdown(self, wait: bool = True, cancel_futures: bool = False):
        self._closed = True
        if cancel_futures:
            for f in self._cancels: f()
        while wait and self._busy > 0: self._idle.wait()
    def __enter__(self) -> ThreadPoolExecutor: return self
    def __exit__(self): self.shutdown()
def _results(futures, timeout: float? = None):
    end = _fibers.cys_time_mono() + (timeout ?? 0.0)
    for f in futures: yield f.result(None if timeout is None else end - _fibers.cys_time_mono())

# The futures in the order in which they finish
def as_completed(fs, timeout: float? = None):
    todo = [f for f in fs]
    end = _fibers.cys_time_mono() + (timeout ?? 0.0)
    signal = _fibers.Waiters()
    for f in todo: f._watchers.append(signal)
    while todo:
        ready = sorted([f for f in todo if f.done()], key=lambda f: f._order)
        for f in ready:
            todo = [g for g in todo if g is not f]
            yield f
        if not ready and not signal.wait(None if timeout is None else end - _fibers.cys_time_mono()): raise TimeoutError(f"{len(todo)} (of {len(fs)}) futures unfinished")
struct DoneAndNotDoneFutures[F]:
    done: list[F]
    not_done: list[F]
    def __iter__(self) -> list[list[F]]: return [self.done, self.not_done]
# Two lists: those that are done and the others
def wait(fs, timeout: float? = None, return_when: str = "ALL_COMPLETED"):
    all = [f for f in fs]
    end = _fibers.cys_time_mono() + (timeout ?? 0.0)
    signal = _fibers.Waiters()
    for f in all: f._watchers.append(signal)
    while True:
        done = [f for f in all if f.done()]
        if len(done) == len(all) or done and return_when == FIRST_COMPLETED or return_when == FIRST_EXCEPTION and any(not f.cancelled() and f.exception() is not None for f in done): break
        if not signal.wait(None if timeout is None else end - _fibers.cys_time_mono()): break
    return DoneAndNotDoneFutures([f for f in all if f.done()], [f for f in all if not f.done()])

# ---------------------------------------------------------------- on all cores

class ProcessFuture[T]:
    _task: Task[T]
    _callbacks: list[fn(ProcessFuture[T]) -> None] = []
    _value: list[T] = []
    _joined: bool = False
    _error: BaseException? = None
    def _join(self):
        if self._joined: return
        self._joined = True
        try: self._value = [self._task.join()]
        except _Exit as e:
            x = SystemExit()
            x._status, x._kind, x.message = e.status, e.kind, e.message
            self._error = x
        except Exception as e: self._error = e
        for f in self._callbacks: f(self)
    def result(self, timeout: float? = None) -> T:
        self._join()
        e = self._error
        if e is not None: raise e
        return self._value[0]
    def exception(self, timeout: float? = None) -> BaseException?:
        self._join()
        return self._error
    def done(self) -> bool: return self._joined or self._task.done()
    def running(self) -> bool: return not self.done()
    def cancel(self) -> bool: return False
    def cancelled(self) -> bool: return False
    def add_done_callback(self, fn: fn(ProcessFuture[T]) -> None): self._callbacks.append(fn)
# sys.exit() inside of a task ends the program, but in a function of the pool it is an exception like any other, as in Python: result() raises it
class _Exit(Exception):
    status: int = 0
    kind: int = 0
def _apply(fn, *args):
    try: return fn(*args)
    except SystemExit as e: raise _Exit(e.message, e._status, e._kind)
class ProcessPoolExecutor:
    _finish: list[fn() -> None] = []
    def __init__(self, max_workers: int? = None, mp_context=None, initializer: (fn() -> None)? = None):
        if max_workers is not None and max_workers <= 0: raise ValueError("max_workers must be greater than 0")
    def submit(self, fn, *args):
        f = ProcessFuture(spawn _apply(fn, *args))
        self._finish.append(lambda: f._join())
        return f
    def map(self, fn, a, b=_Missing(), timeout: float? = None, chunksize: int = 1):
        if isinstance(b, _Missing): return _results([self.submit(fn, x) for x in a], timeout)
        else: return _results([self.submit(fn, x, y) for x, y in zip(a, b)], timeout)
    def shutdown(self, wait: bool = True, cancel_futures: bool = False):
        for f in self._finish: f()
    def __enter__(self) -> ProcessPoolExecutor: return self
    def __exit__(self): self.shutdown()
