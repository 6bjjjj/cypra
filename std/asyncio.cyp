# Many tasks that wait at the same time, like Python's asyncio.
#
#     import asyncio
#     async def fetch(n):
#         await asyncio.sleep(0.1)
#         return n * 2
#     async def main():
#         print(await asyncio.gather(fetch(1), fetch(2)))
#         t = asyncio.create_task(fetch(3))
#         print(await t)
#     asyncio.run(main())
#
# A task runs until it waits: for a sleep, another task, a queue, a lock or the network. Then others run, as in Python, in the same order.
# Every task has a stack of its own (see the module _fibers), so functions that are not async may wait, too: time.sleep(), the modules
# net, http, socket and requests let other tasks run meanwhile. `async for` and `async with` work with ordinary generators and with the
# methods __aiter__, __anext__, __aenter__ and __aexit__.
# Differences from Python: gather() of different types gives a tuple, not a list; return_exceptions=True needs the same type for all and
# gives (value, None) or (None, exception) for each. The event loop has only the methods below; there are no subprocesses, signals,
# transports and protocols.

import _fibers, net as _net, queue as _queue, threading as _threading

type CancelledError = _fibers.CancelledError
type TimeoutError = _TimeoutError
class InvalidStateError(Exception): pass
class IncompleteReadError(EOFError):
    partial: list[u8] = []
    expected: int = 0
FIRST_COMPLETED = "FIRST_COMPLETED"
FIRST_EXCEPTION = "FIRST_EXCEPTION"
ALL_COMPLETED = "ALL_COMPLETED"
struct _Missing: pass

# ---------------------------------------------------------------- futures and tasks

_order = [0]
_names = [0]
_running: dict[int, fn() -> None] = {}          # the unfinished tasks by fiber, as functions that cancel them
_current: dict[int, str] = {}                   # their names

class Future[T]:
    _state: str = "PENDING"
    _value: list[T] = []                        # one element when there is a result
    _error: BaseException? = None
    _when: int = 0
    _name: str = ""
    _fiber: int = -1
    _waiting: _fibers.Waiters = _fibers.Waiters()
    _watchers: list[_fibers.Waiters] = []
    _callbacks: list[fn(Future[T]) -> None] = []
    def _end(self, state: str):
        self._state = state
        _order[0] += 1
        self._when = _order[0]
        self._waiting.wake_all()
        for w in self._watchers: w.wake_all()
        todo = self._callbacks.copy()
        self._callbacks.clear()
        for f in todo: f(self)
    def set_result(self, result: T):
        if self.done(): raise InvalidStateError("invalid state")
        self._value = [result]
        self._end("FINISHED")
    def set_exception(self, exception: BaseException):
        if self.done(): raise InvalidStateError("invalid state")
        self._error = exception
        self._end("FINISHED")
    def _await(self) -> T:
        while not self.done(): self._waiting.wait()
        return self.result()
    def result(self) -> T:
        if self._state == "CANCELLED": raise CancelledError()
        if self._state == "PENDING": raise InvalidStateError("Result is not set.")
        e = self._error
        if e is not None: raise e
        return self._value[0]
    def exception(self) -> BaseException?:
        if self._state == "CANCELLED": raise CancelledError()
        if self._state == "PENDING": raise InvalidStateError("Exception is not set.")
        return self._error
    def done(self) -> bool: return self._state != "PENDING"
    def cancelled(self) -> bool: return self._state == "CANCELLED"
    # A task raises CancelledError where it waits.
    def cancel(self, msg: str? = None) -> bool:
        if self.done(): return False
        if self._fiber >= 0: _fibers.cancel(self._fiber)
        else: self._end("CANCELLED")
        return True
    def add_done_callback(self, fn: fn(Future[T]) -> None):
        if self.done(): fn(self)
        else: self._callbacks.append(fn)
    def get_name(self) -> str: return self._name
    def set_name(self, value: str): self._name = value
    def __repr__(self) -> str: return f"<{'Task' if self._fiber >= 0 else 'Future'} {self._state.lower()}{' name=' + repr(self._name) if self._name else ''}>"

# Starts a coroutine as a task that runs when the caller waits for something
def create_task(coro, name: str? = None, context=None):
    if __gives_value(coro._await()):
        t = Future()
        def work(): t.set_result(coro._await())
        _begin(t, work, name)
        return t
    else:
        u = Future[str?]()
        def run():
            coro._await()
            u.set_result(None)
        _begin(u, run, name)
        return u
def _begin(t, work: fn() -> None, name: str?):
    _names[0] += 1
    t._name = name ?? f"Task-{_names[0] + 1}"
    def body():
        me = _fibers.cys_fiber_now()
        try: work()
        except CancelledError: t._end("CANCELLED")
        except SystemExit as e:
            t._error = e
            t._end("FINISHED")
            _leaving.append(e)
            _fibers.cancel(_caller[0])
        except Exception as e:
            t._error = e
            t._end("FINISHED")
        del _running[me]
        del _current[me]
    t._fiber = _fibers.start(body, False)
    _running[t._fiber] = lambda: _fibers.cancel(t._fiber)
    _current[t._fiber] = t._name
# A task for anything that can be awaited
def ensure_future(coro_or_future):
    if isinstance(coro_or_future, Future): return coro_or_future
    else: return create_task(coro_or_future)

# sys.exit() in a task ends everything, as in Python: the coroutine that run() was called with is cancelled, and then run() raises the SystemExit.
_leaving: list[SystemExit] = []
_caller = [0]           # the fiber of run()
def _leave():
    _fibers._cancelled.discard(_caller[0])
    if _leaving: raise _leaving.pop(0)

# Runs the coroutine until it ends; tasks that are left then are cancelled.
def run(main, debug: bool? = None, loop_factory=None):
    _names[0] = 0
    _caller[0] = _fibers.cys_fiber_now()
    _leaving.clear()
    _fibers.interrupt_cancels(True)
    if __gives_value(main._await()):
        try:
            r = main._await()
            _leave()
            return r
        except CancelledError:
            _leave()
            if _fibers.interrupt_cancels(False): raise KeyboardInterrupt()
            raise
        finally:
            _fibers.interrupt_cancels(False)
            _cancel_all()
    else:
        try:
            main._await()
            _leave()
        except CancelledError:
            _leave()
            if _fibers.interrupt_cancels(False): raise KeyboardInterrupt()
            raise
        finally:
            _fibers.interrupt_cancels(False)
            _cancel_all()
def _cancel_all():
    while _running:
        for f in list(_running.values()): f()
        _fibers.pause()
class Runner:
    def run(self, coro): return run(coro)
    def __enter__(self) -> Runner: return self
    def __exit__(self): pass
    def close(self): pass

# ---------------------------------------------------------------- waiting

struct _Sleep[T]:
    _seconds: float
    _value: T
    def _await(self) -> T:
        if self._seconds <= 0.0: _fibers.pause()
        else: _fibers.sleep(self._seconds)
        return self._value
struct _Pause:
    _seconds: float
    def _await(self):
        if self._seconds <= 0.0: _fibers.pause()
        else: _fibers.sleep(self._seconds)
def sleep(delay: float, result=_Missing()):
    if isinstance(result, _Missing): return _Pause(delay)
    else: return _Sleep(delay, result)

# All results, in the order of the arguments. The first exception is raised at once; the other tasks go on.
def gather(*aws, return_exceptions: Literal = False):
    if isinstance(aws, ((),)): return _Nothing()
    elif isinstance(aws, vartuple): return _gathered([ensure_future(a) for a in aws], return_exceptions)
    else: return _GatheredTuple(_tasks_of(aws))
struct _Nothing:
    def _await(self) -> list[int]: return []
def _gathered(tasks, both: Literal):
    if both: return _GatheredBoth(tasks)
    else: return _Gathered(tasks)
def _tasks_of(aws):
    if isinstance(aws, ((),)): return ()
    else: return (ensure_future(aws[0]),) + _tasks_of(aws[1:])
class _Gathered[T]:
    _tasks: list[Future[T]]
    def _await(self) -> list[T]:
        _wait_all(self._tasks)
        return [t.result() for t in self._tasks]
class _GatheredBoth[T]:
    _tasks: list[Future[T]]
    def _await(self) -> list[(T?, BaseException?)]:
        for t in self._tasks:
            while not t.done(): t._waiting.wait()
        return [(None if t.cancelled() or t._error is not None else t.result(), t._error) for t in self._tasks]
class _GatheredTuple[P]:
    _tasks: P
    def _await(self): return _results_of(self._tasks)
def _results_of(tasks):
    if isinstance(tasks, ((),)): return ()
    else: return (tasks[0]._await(),) + _results_of(tasks[1:])
def _wait_all(tasks):
    signal = _fibers.Waiters()
    for t in tasks: t._watchers.append(signal)
    while True:
        for t in tasks:
            if t.done() and (t._error is not None or t.cancelled()): t.result()
        if all(t.done() for t in tasks): return
        signal.wait()

# The result, or TimeoutError after so many seconds; the task is cancelled then.
async def wait_for(fut, timeout: float?):
    t = ensure_future(fut)
    if timeout is None: return t._await()
    end = _fibers.cys_time_mono() + timeout
    while not t.done():
        left = end - _fibers.cys_time_mono()
        if left <= 0.0 or not t._waiting.wait(left):
            t.cancel()
            _fibers.pause()
            raise TimeoutError()
    return t.result()
struct _Waited[F]:
    done: list[F]
    pending: list[F]
    def __iter__(self) -> list[list[F]]: return [self.done, self.pending]
# (done, pending)
async def wait(aws, timeout: float? = None, return_when: str = "ALL_COMPLETED"):
    tasks = [ensure_future(a) for a in aws]
    end = _fibers.cys_time_mono() + (timeout ?? 0.0)
    signal = _fibers.Waiters()
    for t in tasks: t._watchers.append(signal)
    while True:
        n = sum(1 for t in tasks if t.done())
        failed = any(t.done() and not t.cancelled() and t._error is not None for t in tasks)
        if n == len(tasks) or n > 0 and return_when == FIRST_COMPLETED or failed and return_when == FIRST_EXCEPTION: break
        left = end - _fibers.cys_time_mono()
        if timeout is not None and left <= 0.0: break
        signal.wait(None if timeout is None else left)
    return _Waited([t for t in tasks if t.done()], [t for t in tasks if not t.done()])
# Awaitables that give the results in the order in which they come
def as_completed(aws, timeout: float? = None):
    tasks = [ensure_future(a) for a in aws]
    signal = _fibers.Waiters()
    for t in tasks: t._watchers.append(signal)
    for _ in range(len(tasks)):
        while not any(t.done() for t in tasks): signal.wait(timeout)
        first = min([t for t in tasks if t.done()], key=lambda t: t._when)
        tasks = [t for t in tasks if t is not first]
        yield first
def shield(arg): return ensure_future(arg)
# Runs an ordinary function; the others wait while it calculates, but not while it waits itself.
async def to_thread(func, *args, **kwargs): return func(*args, **kwargs)
def current_task(loop=None) -> _TaskInfo?:
    me = _fibers.cys_fiber_now()
    return _TaskInfo(_current[me]) if me in _current else _TaskInfo("Task-1")
struct _TaskInfo:
    _name: str
    def get_name(self) -> str: return self._name
def all_tasks(loop=None) -> list[_TaskInfo]: return [_TaskInfo("Task-1")] + [_TaskInfo(n) for n in _current.values()]
def iscoroutine(obj) -> bool: return isinstance(obj, Coroutine)

# async with asyncio.timeout(2): ...
class timeout:
    delay: float?
    _over: bool = False
    _done: bool = False
    def __enter__(self) -> timeout:
        d = self.delay
        if d is not None:
            me = _fibers.cys_fiber_now()
            seconds: float = d
            def watch():
                _fibers.sleep(seconds)
                if not self._done:
                    self._over = True
                    _fibers.cancel(me)
            _fibers.start(watch, False)
        return self
    def expired(self) -> bool: return self._over
    def __exit__(self, kind, e, trace):
        self._done = True
        if self._over and e is not None: raise TimeoutError()
# async with asyncio.TaskGroup() as tg: tg.create_task(f()): waits for all of them at the end; when one fails, the others are cancelled.
class TaskGroup:
    _waits: list[fn() -> None] = []
    _stops: list[fn() -> bool] = []
    def create_task(self, coro, name: str? = None):
        t = create_task(coro, name)
        def finish(): t._await()
        self._waits.append(finish)
        self._stops.append(lambda: t.cancel())
        return t
    def __enter__(self) -> TaskGroup: return self
    def __exit__(self, kind, e, trace):
        first: BaseException? = None
        if e is not None:
            for f in self._stops: f()
        for f in self._waits:
            try: f()
            except CancelledError: pass
            except Exception as x:
                if first is None:
                    first = x
                    for g in self._stops: g()
        if e is None and first is not None: raise first!

# ---------------------------------------------------------------- queues and locks

class QueueEmpty(Exception): pass
class QueueFull(Exception): pass
class Queue[T]:
    _q: _queue.Queue[T]
    def __init__(self, maxsize: int = 0): self._q = _queue.Queue[T](maxsize)
    def _format(self) -> str:
        s = f"maxsize={self._q.maxsize}"
        if not self._q.empty(): s += f" _queue={self._q._all()}"
        if self._q.unfinished_tasks > 0: s += f" tasks={self._q.unfinished_tasks}"
        return s
    def __str__(self) -> str: return f"<{type(self).__name__} {self._format()}>"
    def __repr__(self) -> str: return f"<{type(self).__name__} at 0x{id(self):x} {self._format()}>"
    @property
    def maxsize(self) -> int: return self._q.maxsize
    async def put(self, item: T): self._q.put(item)
    async def get(self) -> T: return self._q.get()
    async def join(self): self._q.join()
    def put_nowait(self, item: T):
        if self._q.full(): raise QueueFull()
        self._q.put(item)
    def get_nowait(self) -> T:
        if self._q.empty(): raise QueueEmpty()
        return self._q.get()
    def task_done(self): self._q.task_done()
    def qsize(self) -> int: return self._q.qsize()
    def empty(self) -> bool: return self._q.empty()
    def full(self) -> bool: return self._q.full()
class PriorityQueue[T](Queue[T]):
    def __init__(self, maxsize: int = 0): self._q = _queue.PriorityQueue[T](maxsize)
class LifoQueue[T](Queue[T]):
    def __init__(self, maxsize: int = 0): self._q = _queue.LifoQueue[T](maxsize)
class Lock:
    _l: _threading.Lock = _threading.Lock()
    async def acquire(self) -> bool: return self._l.acquire()
    def release(self):
        if not self._l.locked(): raise RuntimeError("Lock is not acquired.")
        self._l.release()
    def locked(self) -> bool: return self._l.locked()
    def __enter__(self): self._l.acquire()
    def __exit__(self): self._l.release()
class Semaphore:
    _s: _threading.Semaphore
    def __init__(self, value: int = 1): self._s = _threading.Semaphore(value)
    async def acquire(self) -> bool: return self._s.acquire()
    def release(self): self._s.release()
    def locked(self) -> bool: return self._s._value == 0
    def __enter__(self): self._s.acquire()
    def __exit__(self): self._s.release()
class BoundedSemaphore(Semaphore):
    def __init__(self, value: int = 1): self._s = _threading.BoundedSemaphore(value)
class Event:
    _e: _threading.Event = _threading.Event()
    async def wait(self) -> bool: return self._e.wait()
    def set(self): self._e.set()
    def clear(self): self._e.clear()
    def is_set(self) -> bool: return self._e.is_set()
class Condition:
    _c: _threading.Condition
    def __init__(self): self._c = _threading.Condition()
    async def acquire(self) -> bool: return self._c.acquire()
    def release(self): self._c.release()
    async def wait(self) -> bool: return self._c.wait()
    async def wait_for(self, predicate: fn() -> bool) -> bool: return self._c.wait_for(predicate)
    def notify(self, n: int = 1): self._c.notify(n)
    def notify_all(self): self._c.notify_all()
    def __enter__(self): self._c.acquire()
    def __exit__(self): self._c.release()

# ---------------------------------------------------------------- the event loop

class _Loop:
    def run_until_complete(self, future):
        if __gives_value(future._await()): return future._await()
        else: future._await()
    def create_task(self, coro, name: str? = None): return create_task(coro, name)
    def create_future(self): return Future()
    def time(self) -> float: return _fibers.cys_time_mono()
    def is_running(self) -> bool: return True
    def is_closed(self) -> bool: return False
    def close(self): pass
    def stop(self): pass
    def run_in_executor(self, executor, func, *args): return create_task(to_thread(func, *args))
    def call_soon(self, callback, *args): self.call_later(0.0, callback, *args)
    def call_later(self, delay: float, callback, *args):
        def later():
            _fibers.sleep(delay)
            callback(*args)
        _fibers.start(later, False)
_loop = _Loop()
def get_event_loop() -> _Loop: return _loop
def get_running_loop() -> _Loop: return _loop
def new_event_loop() -> _Loop: return _loop
def set_event_loop(loop): pass

# ---------------------------------------------------------------- network

class StreamReader:
    _c: _net.Connection
    # Up to n bytes, or everything up to the end of the connection
    async def read(self, n: int = -1) -> list[u8]:
        if n >= 0: return self._c.recv(n)
        out: list[u8] = []
        while True:
            b = self._c.recv(65536)
            if not b: return out
            out.extend(b)
    async def readline(self) -> list[u8]: return self._line()
    def _line(self) -> list[u8]:
        out: list[u8] = []
        while True:
            b = self._c.recv(1)
            out.extend(b)
            if not b or b[0] == 10: return out
    async def readexactly(self, n: int) -> list[u8]:
        out: list[u8] = []
        while len(out) < n:
            b = self._c.recv(n - len(out))
            if not b: raise IncompleteReadError(f"{len(out)} bytes read on a total of {n} expected bytes", partial=out, expected=n)
            out.extend(b)
        return out
    async def readuntil(self, separator: list[u8] = b"\n") -> list[u8]:
        out: list[u8] = []
        while not out.endswith(separator):
            b = self._c.recv(1)
            if not b: raise IncompleteReadError(f"{len(out)} bytes read on a total of undefined expected bytes", partial=out)
            out.extend(b)
        return out
    def at_eof(self) -> bool: return self._c.at_eof()
    def __iter__(self) -> Iterator[list[u8]]:
        while True:
            line = self._line()
            if not line: return
            yield line
class StreamWriter:
    _c: _net.Connection
    _peer: (str, int)
    def write(self, data: list[u8]): self._c.send(data)
    def writelines(self, data: list[list[u8]]):
        for d in data: self._c.send(d)
    async def drain(self): _fibers.pause()
    def close(self): self._c.close()
    async def wait_closed(self): pass
    def is_closing(self) -> bool: return self._c.closed
    def write_eof(self): self._c.shutdown()
    def get_extra_info(self, name: str, default=None) -> (str, int): return self._peer
async def open_connection(host: str, port: int, ssl: bool? = None) -> (StreamReader, StreamWriter):
    c = _net.connect_tls(host, port) if ssl ?? False else _net.connect(host, port)
    return (StreamReader(c), StreamWriter(c, (host, port)))
struct _ServerSocket:
    _host: str
    _port: int
    def getsockname(self) -> (str, int): return (self._host, self._port)
class Server:
    _l: _net.Listener
    _open: bool = True
    async def serve_forever(self):
        while self._open: _fibers.sleep(0.05)
    def close(self):
        self._open = False
        self._l.close()
    async def wait_closed(self): pass
    def is_serving(self) -> bool: return self._open
    @property
    def port(self) -> int: return self._l.port
    @property
    def sockets(self) -> list[_ServerSocket]: return [_ServerSocket(self._l.host, self._l.port)]
    def __enter__(self) -> Server: return self
    def __exit__(self): self.close()
# Calls client_connected_cb(reader, writer) as a task for every connection
async def start_server(client_connected_cb, host: str? = None, port: int = 0) -> Server:
    s = Server(_net.listen(port, host ?? ""))
    def accept():
        while s._open:
            try: c = s._l.accept()
            except OSError:
                _fibers.sleep(0.01)                     # closed, or no more sockets: then some client will go
                continue
            _serve(client_connected_cb, c)
    _fibers.start(accept, False)
    return s
def _serve(f, c: _net.Connection):
    def one():
        try: f(StreamReader(c), StreamWriter(c, ("127.0.0.1", 0)))._await()
        except OSError: pass
        except Exception as e: eprint(f"Unhandled exception in client_connected_cb\n{type(e)}: {e}")
        c.close()
    _fibers.start(one, False)
