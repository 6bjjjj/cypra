# Leveled log messages, like Python's logging.
#
#     logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(message)s")
#     log = logging.getLogger("app.db")
#     log.info(f"connected to {host}")
#     log.addHandler(logging.FileHandler("app.log"))
#
#
# log.info("%s has %d items", name, n) works as well, with up to 6 values; the text is only made when the level is enabled.
# Differences from Python: exception() takes the exception as its second argument, and there is no exc_info. The registry of loggers belongs to the main thread, so spawned functions cannot
# call getLogger or logging.info: pass them a Logger (it is copied; a FileHandler cannot be), or create one there with
# logging.Logger("name") and addHandler.

import datetime as _dt
import os.path as _path
import sys as _sys

extern def cys_time_now() -> float threadsafe
extern def cys_pid() -> int threadsafe
extern def cys_rename(src: str, dst: str, replace: bool) threadsafe
extern def cys_remove(path: str) threadsafe

NOTSET = 0
DEBUG = 10
INFO = 20
WARNING = 30
ERROR = 40
CRITICAL = 50
BASIC_FORMAT = "%(levelname)s:%(name)s:%(message)s"

def getLevelName(level: int) -> str:
    match level:
        case 0: return "NOTSET"
        case 10: return "DEBUG"
        case 20: return "INFO"
        case 30: return "WARNING"
        case 40: return "ERROR"
        case 50: return "CRITICAL"
        case _: return f"Level {level}"
# A level as a number or by name ("INFO").
def _level(level) -> int:
    if isinstance(level, str):
        i = ["NOTSET", "DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"].index(level.upper().replace("FATAL", "CRITICAL")) if level.upper() in "NOTSET DEBUG INFO WARNING ERROR CRITICAL FATAL".split() else -1
        if i < 0: raise ValueError(f"Unknown level: {level!r}")
        return i * 10
    else: return level

class LogRecord:
    name: str
    levelno: int
    message: str
    created: float              # Unix time
    @property
    def levelname(self) -> str: return getLevelName(self.levelno)

# %(name)s, %(levelname)s, %(levelno)s, %(message)s, %(asctime)s, %(created)f, %(msecs)03d and %(process)d, with widths like %(name)-10s.
# datefmt is for strftime; without it asctime looks like 2024-05-01 13:00:59,123.
class Formatter:
    _text: list[str]            # text before each field, and at the end
    _fields: list[(str, str)]   # field name, format spec
    _datefmt: str
    def __init__(self, fmt: str = "%(message)s", datefmt: str = ""):
        self._text = []
        self._fields = []
        self._datefmt = datefmt
        text = ""
        i = 0
        while i < len(fmt):
            j = fmt.find("%", i)
            if j < 0: break
            text += fmt[i:j]
            end = fmt.find(")", j)
            if fmt[j:j + 2] == "%%":
                text += "%"
                i = j + 2
                continue
            if fmt[j + 1:j + 2] != "(" or end < 0: raise ValueError(f"Invalid format {fmt!r} for '%' style")
            k = end + 1
            while k < len(fmt) and (fmt[k].isdigit() or fmt[k] in "-+ #."): k += 1
            field, width, kind = fmt[j + 2:end], fmt[end + 1:k], fmt[k:k + 1]
            if field not in ["name", "levelname", "levelno", "message", "asctime", "created", "msecs", "process"]: raise ValueError(f"Formatting field not found in record: {field!r}")
            if not kind or kind not in "sdf": raise ValueError(f"Invalid format {fmt!r} for '%' style")
            self._text.append(text)
            text = ""
            align = "<" if width.startswith("-") else ">"
            number = kind == "f" or (kind == "d" and field in ["levelno", "msecs", "process"])
            self._fields.append((field, width.lstrip("-") + kind if number else align + width.lstrip("-") if width else ""))
            i = k + 1
        self._text.append(text + fmt[i:])
    def formatTime(self, r: LogRecord) -> str:
        d = _dt.datetime.fromtimestamp(r.created)
        return d.strftime(self._datefmt) if self._datefmt else f"{d.isoformat(' ', 'seconds')},{d.microsecond // 1000:03d}"
    def format(self, r: LogRecord) -> str:
        out = self._text[0]
        for i, (field, spec) in enumerate(self._fields):
            match field:
                case "message": out += f"{r.message:{spec}}"
                case "levelname": out += f"{r.levelname:{spec}}"
                case "name": out += f"{r.name:{spec}}"
                case "asctime": out += f"{self.formatTime(r):{spec}}"
                case "levelno": out += f"{r.levelno:{spec.lstrip('<>')}}"
                case "process": out += f"{cys_pid():{spec.lstrip('<>')}}"
                case "msecs": out += f"{int(r.created * 1000) % 1000:{spec.lstrip('<>')}}"
                case _: out += f"{r.created:{spec.lstrip('<>')}}"
            out += self._text[i + 1]
        return out

# Handlers send records somewhere. Subclasses implement emit.
class Handler:
    level: int = NOTSET
    formatter: Formatter = Formatter()
    def emit(self, record: LogRecord): raise NotImplementedError("emit must be implemented by Handler subclasses")
    def setLevel(self, level): self.level = _level(level)
    def setFormatter(self, f: Formatter): self.formatter = f
    def format(self, record: LogRecord) -> str: return self.formatter.format(record)
    def flush(self): pass
    def close(self): pass
# Writes to "stderr" or "stdout". (basicConfig also takes sys.stderr and sys.stdout.)
class StreamHandler(Handler):
    stream: str
    def __init__(self, stream: str = "stderr"):
        self.level = NOTSET
        self.formatter = Formatter()
        self.stream = stream
    def emit(self, record: LogRecord):
        if self.stream == "stdout": print(self.format(record))
        else: eprint(self.format(record))
def _stream(x) -> str:
    if isinstance(x, str): return x
    elif isinstance(x, _sys.Stdout): return "stdout"
    else: return "stderr"
# Appends to a file (mode "w" starts it anew); every message is on disk at once.
class FileHandler(Handler):
    path: str
    _file: File
    _encoding: str?
    _errors: str?
    def __init__(self, path: str, mode: str = "a", encoding: str? = None, delay: bool = False, errors: str? = None):
        self.level = NOTSET
        self.formatter = Formatter()
        self.path = _path.abspath(path)
        self._encoding = encoding
        self._errors = errors
        self._file = open(path, mode, encoding=encoding, errors=errors)
    def emit(self, record: LogRecord):
        self._file.write(self.format(record) + "\n")
        self._file.flush()
    def close(self): self._file.close()
# Starts a new file when the current one would grow beyond maxBytes and keeps backupCount old ones: app.log.1, app.log.2 ...
class RotatingFileHandler(FileHandler):
    maxBytes: int
    backupCount: int
    def __init__(self, path: str, mode: str = "a", maxBytes: int = 0, backupCount: int = 0, encoding: str? = None, delay: bool = False, errors: str? = None):
        super().__init__(path, "a" if maxBytes > 0 else mode, encoding, delay, errors)
        self.maxBytes = maxBytes
        self.backupCount = backupCount
    def emit(self, record: LogRecord):
        line = self.format(record) + "\n"
        size = self._file.tell()
        if self.maxBytes > 0 and size > 0 and size + len(line) >= self.maxBytes: self.doRollover()
        self._file.write(line)
        self._file.flush()
    def doRollover(self):
        self._file.close()
        for i in range(self.backupCount, 0, -1):
            src = self.path if i == 1 else f"{self.path}.{i - 1}"
            if _path.exists(src): cys_rename(src, f"{self.path}.{i}", True)
        self._file = open(self.path, "w", encoding=self._encoding, errors=self._errors)
# Keeps the formatted messages in a list; handy in tests.
class ListHandler(Handler):
    messages: list[str] = []
    def emit(self, record: LogRecord): self.messages.append(self.format(record))

# "%s: %d" with the values of a log call put in. Without values the text stays as it is, so that "100% done" is fine.
struct _No: pass
def _fill(text: str, a, b, c, d, e, f) -> str:
    if isinstance(a, _No): return text
    elif isinstance(b, _No):
        # logging.info("%(a)s", {"a": 1}): a dict gives the values by name, but an empty one is a value like others
        if isinstance(a, dict): return text % a if a else text % (a,)
        elif hasattr(a, "_format_mapping"): return text % a if a._format_mapping() == 2 and len(a) > 0 else text % (a,)      # a json.Value
        elif hasattr(a, "keys") and hasattr(a, "items"): return text % a if len(a) > 0 else text % (a,)                     # OrderedDict, Counter
        else: return text % (a,)
    elif isinstance(c, _No): return text % (a, b)
    elif isinstance(d, _No): return text % (a, b, c)
    elif isinstance(e, _No): return text % (a, b, c, d)
    elif isinstance(f, _No): return text % (a, b, c, d, e)
    else: return text % (a, b, c, d, e, f)
# A message whose values do not fit, or whose text cannot be made, is a mistake in the program, but no reason to end it: it is told on stderr, as in Python
def _filled(text: str, a, b, c, d, e, f) -> str?:
    try: return _fill(text, a, b, c, d, e, f)
    except Exception as x: eprint(f"--- Logging error ---\n{type(x)}: {x}\nMessage: {text!r}")
    return None

class Logger:
    name: str
    level: int = NOTSET
    parent: Logger? = None
    propagate: bool = True
    disabled: bool = False
    handlers: list[Handler] = []
    def setLevel(self, level): self.level = _level(level)
    # The own level, or that of the nearest parent that has one.
    def getEffectiveLevel(self) -> int:
        x: Logger? = self
        while x is not None:
            if x.level != NOTSET: return x.level
            x = x.parent
        return NOTSET
    def isEnabledFor(self, level: int) -> bool: return not self.disabled and level >= self.getEffectiveLevel()
    def addHandler(self, h: Handler):
        if not any(x is h for x in self.handlers): self.handlers.append(h)
    def removeHandler(self, h: Handler): self.handlers = [x for x in self.handlers if x is not h]
    def hasHandlers(self) -> bool:
        x: Logger? = self
        while x is not None:
            if x.handlers: return True
            x = x.parent if x.propagate else None
        return False
    # Passes a record to the handlers of this logger and of its parents.
    def handle(self, r: LogRecord):
        found = False
        x: Logger? = self
        while x is not None:
            for h in x.handlers:
                found = True
                if r.levelno >= h.level: h.emit(r)
            x = x.parent if x.propagate else None
        if not found and r.levelno >= WARNING: eprint(r.message)        # nothing is configured
    def log(self, level: int, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()):
        if self.isEnabledFor(level):
            text = _filled(str(msg), a, b, c, d, e, f)
            if text is not None: self.handle(LogRecord(self.name, level, text, cys_time_now()))
    def debug(self, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): self.log(DEBUG, msg, a, b, c, d, e, f)
    def info(self, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): self.log(INFO, msg, a, b, c, d, e, f)
    def warning(self, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): self.log(WARNING, msg, a, b, c, d, e, f)
    def error(self, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): self.log(ERROR, msg, a, b, c, d, e, f)
    def critical(self, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): self.log(CRITICAL, msg, a, b, c, d, e, f)
    # An error with the exception that caused it.
    def exception(self, msg, e: Exception): self.log(ERROR, f"{msg}\n{type(e)}: {e.message}")
    def getChild(self, suffix: str) -> Logger: return getLogger(f"{self.name}.{suffix}" if self is not _root else suffix)
    def __repr__(self) -> str: return f"<Logger {self.name} ({getLevelName(self.getEffectiveLevel())})>"

_root = Logger("root", WARNING)
_loggers: dict[str, Logger] = {}

# The logger with this name, always the same object; "a.b" passes its records on to "a". Without a name the root logger.
def getLogger(name: str = "") -> Logger:
    if name == "" or name == "root": return _root
    old = _loggers.get(name)
    if old is not None: return old
    r = Logger(name, NOTSET, getLogger(name[:name.rfind(".")]) if "." in name else _root)
    _loggers[name] = r
    return r

# Gives the root logger a handler for a file or a stream, or the given `handlers`, unless it has one already (force=True replaces it).
def basicConfig(level=WARNING, format: str = BASIC_FORMAT, datefmt: str = "", filename: str = "", filemode: str = "a", stream="stderr", force: bool = False,
                handlers: list[Handler] = []):
    if _root.handlers and not force: return
    for x in _root.handlers: x.close()
    h: Handler = FileHandler(filename, filemode) if filename else StreamHandler(_stream(stream))
    _root.handlers = handlers.copy() if handlers else [h]
    for x in _root.handlers: x.setFormatter(Formatter(format, datefmt))
    _root.setLevel(level)

def log(level: int, msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()):
    basicConfig(_root.level)
    _root.log(level, msg, a, b, c, d, e, f)
def debug(msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): log(DEBUG, msg, a, b, c, d, e, f)
def info(msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): log(INFO, msg, a, b, c, d, e, f)
def warning(msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): log(WARNING, msg, a, b, c, d, e, f)
def error(msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): log(ERROR, msg, a, b, c, d, e, f)
def critical(msg, a=_No(), b=_No(), c=_No(), d=_No(), e=_No(), f=_No()): log(CRITICAL, msg, a, b, c, d, e, f)
def exception(msg, e: Exception): log(ERROR, f"{msg}\n{type(e)}: {e.message}")
# Closes the handlers of all loggers.
def shutdown():
    for h in _root.handlers: h.close()
    for x in _loggers.values():
        for h in x.handlers: h.close()
