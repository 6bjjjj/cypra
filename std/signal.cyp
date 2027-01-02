# Functions that run when a signal arrives, like Python's signal.
#
#     import signal
#     def stop(number, frame): ...
#     signal.signal(signal.SIGTERM, stop)
#
# The main thread calls them, at the next place where it waits: sleep(), input(), join(), wait(), a queue, a channel, a socket, a child process, a pipe. Without a function
# Ctrl+C raises KeyboardInterrupt at such a place, and also in a loop that only makes objects. When the program does not get to one for two seconds, or the same signal
# comes twice, it ends. There is no alarm(). `frame` is always None.

extern def cys_signal_function(f: fn(int) -> None)
extern def cys_signal_use(number: int, use: int) threadsafe
extern def cys_signal_raise(number: int) threadsafe
extern def cys_platform() -> str threadsafe
import time as _time
_WINDOWS = cys_platform() == "windows"

SIGHUP = 1
SIGINT = 2
SIGQUIT = 3
SIGILL = 4
SIGABRT = 22 if _WINDOWS else 6
SIGFPE = 8
SIGKILL = 9
SIGUSR1 = 10
SIGSEGV = 11
SIGUSR2 = 12
SIGPIPE = 13
SIGALRM = 14
SIGTERM = 15
SIGBREAK = 21
_names = {1: "SIGHUP", 2: "SIGINT", 3: "SIGQUIT", 4: "SIGILL", 6: "SIGABRT", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGUSR1", 11: "SIGSEGV", 12: "SIGUSR2", 13: "SIGPIPE", 14: "SIGALRM", 15: "SIGTERM"}
if _WINDOWS: _names = {2: "SIGINT", 4: "SIGILL", 8: "SIGFPE", 11: "SIGSEGV", 15: "SIGTERM", 21: "SIGBREAK", 22: "SIGABRT"}

# Signals(number).name
struct Signals:
    value: int
    @property
    def name(self) -> str:
        if self.value not in _names: raise ValueError(f"{self.value} is not a valid Signals")
        return _names[self.value]
    def __repr__(self) -> str: return f"<Signals.{self.name}: {self.value}>"
    def __str__(self) -> str: return str(self.value)
struct Frame:
    f_lineno: int
# What signal() gets and gives: SIG_DFL, SIG_IGN or a function
class Handler:
    _use: int
    _call: fn(int, Frame?) -> None
    def __init__(self, use: int, call: fn(int, Frame?) -> None):
        self._use = use
        self._call = call
    def __call__(self, number: int, frame: Frame? = None):
        f = self._call
        f(number, frame)
def _nothing(number: int, frame: Frame?): pass
SIG_DFL = Handler(0, _nothing)
SIG_IGN = Handler(1, _nothing)
_handlers: dict[int, Handler] = {}
_ran = [0]
def _dispatch(number: int):
    _ran[0] += 1
    h = _handlers.get(number)
    if h is not None: h(number, None)
_hook: list[fn(int) -> None] = []

def signal(signalnum: int, handler) -> Handler:
    if isinstance(handler, Handler): return _set(signalnum, handler)
    else:
        def call(number: int, frame: Frame?): handler(number, frame)
        return _set(signalnum, Handler(2, call))
def _set(number: int, h: Handler) -> Handler:
    if number not in _names: raise ValueError("invalid signal value" if _WINDOWS else "signal number out of range")
    if not _hook:
        _hook.append(_dispatch)
        cys_signal_function(_hook[0])
    old = getsignal(number)
    _handlers[number] = h
    cys_signal_use(number, h._use)
    return old
def getsignal(signalnum: int) -> Handler: return _handlers.get(signalnum) ?? SIG_DFL
def default_int_handler(number: int, frame: Frame?): raise KeyboardInterrupt()
def raise_signal(signalnum: int): cys_signal_raise(signalnum)
def strsignal(signalnum: int) -> str? :
    if signalnum == SIGINT: return "Interrupt"
    if signalnum == SIGTERM: return "Terminated"
    return _names.get(signalnum)
# Waits until a function for a signal has run
def pause():
    n = _ran[0]
    while _ran[0] == n: _time.sleep(0.05)
