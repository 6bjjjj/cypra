# The program and its standard streams, like Python's sys.
#
#     if len(sys.argv) < 2: sys.exit("usage: tool file")
#     for line in sys.stdin: sys.stdout.write(line.upper())
#
# Differences from Python: version_info says 3.12, the version whose results Cypra follows; implementation.name is "cypra". path, modules, settrace(), getrefcount() and the like do not exist.

extern def cys_args() -> list[str] threadsafe
extern def cys_platform() -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe
extern def cy_out_flush() threadsafe
extern def cys_exe_path() -> str threadsafe
extern def cys_raised_type() -> str threadsafe
extern def cys_raised_text() -> str threadsafe
extern def cys_isatty(fd: int) -> bool threadsafe
extern def cys_input_ended() -> bool threadsafe

argv = cys_args()
_OS = cys_platform()
platform = "win32" if _OS == "windows" else "darwin" if _OS == "macos" else _OS
maxsize = 9223372036854775807
byteorder = "little"
executable = cys_exe_path()             # this program
version = "3.12.0 (Cypra 0.1.0)"
api_version = 1013
hexversion = 0x030C00F0
maxunicode = 0x10FFFF
copyright = ""
dont_write_bytecode = True
prefix = ""
exec_prefix = ""
base_prefix = ""
flags = 0
ps1 = ">>> "
ps2 = "... "
warnoptions: list[str] = []

struct VersionInfo:
    major: int
    minor: int
    micro: int
    releaselevel: str
    serial: int
    def _part(self, i: int) -> int: return [self.major, self.minor, self.micro][i]
    # version_info[:2] is a tuple of its numbers
    def __getitem__(self, i: Literal):
        if isinstance(i, slice): return tuple([self.major, self.minor, self.micro][i.start:i.stop])
        elif i == 3: return self.releaselevel
        elif i == 4: return self.serial
        else: return self._part(i)
    # Compares with a tuple of up to three numbers
    def _order(self, o) -> int:
        i = 0
        for x in o:
            if i < 3 and self._part(i) != x: return -1 if self._part(i) < x else 1
            i += 1
        return 1
    def __ge__(self, o) -> bool: return self._order(o) >= 0
    def __gt__(self, o) -> bool: return self._order(o) > 0
    def __lt__(self, o) -> bool: return self._order(o) < 0
    def __le__(self, o) -> bool: return self._order(o) <= 0
    def __eq__(self, o) -> bool: return False
    def __repr__(self) -> str: return f"sys.version_info(major={self.major}, minor={self.minor}, micro={self.micro}, releaselevel={self.releaselevel!r}, serial={self.serial})"
version_info = VersionInfo(3, 12, 0, "final", 0)
struct Implementation:
    name: str
    cache_tag: str
implementation = Implementation("cypra", "cypra-010")
struct FloatInfo:
    max: float
    max_exp: int
    max_10_exp: int
    min: float
    min_exp: int
    min_10_exp: int
    dig: int
    mant_dig: int
    epsilon: float
    radix: int
    rounds: int
    def __repr__(self) -> str: return f"sys.float_info(max={self.max}, max_exp={self.max_exp}, max_10_exp={self.max_10_exp}, min={self.min}, min_exp={self.min_exp}, min_10_exp={self.min_10_exp}, dig={self.dig}, mant_dig={self.mant_dig}, epsilon={self.epsilon}, radix={self.radix}, rounds={self.rounds})"
float_info = FloatInfo(1.7976931348623157e+308, 1024, 308, 2.2250738585072014e-308, -1021, -307, 15, 53, 2.220446049250313e-16, 2, 1)

def getdefaultencoding() -> str: return "utf-8"
def getfilesystemencoding() -> str: return "utf-8"
# The stack is 64 MB or more; what is set here changes nothing.
def getrecursionlimit() -> int: return 1000000
def setrecursionlimit(limit: int): pass
def set_int_max_str_digits(maxdigits: int): pass
def get_int_max_str_digits() -> int: return 0
def intern(string: str) -> str: return string
def is_finalizing() -> bool: return False
def getswitchinterval() -> float: return 0.005
def setswitchinterval(interval: float): pass
# About as many bytes as the value takes without what it leads to
def getsizeof(object, default: int = 0) -> int:
    if isinstance(object, (int, float)): return 8
    elif isinstance(object, bool): return 1
    elif isinstance(object, str): return 32 + len(object.encode())
    elif isinstance(object, list): return 32 + 8 * len(object)
    elif isinstance(object, (dict, set)): return 64 + 32 * len(object)
    else: return 32
struct ExceptionType:
    _name: str
    @property
    def __name__(self) -> str: return self._name
    def __repr__(self) -> str: return f"<class '{self._name}'>"
# (type, value, None) of the exception that is being handled. The type has a __name__; the value is an Exception with the same text.
def exc_info() -> (ExceptionType, Exception, str?): return (ExceptionType(cys_raised_type()), Exception(cys_raised_text()), None)
def exception() -> Exception?: return Exception(cys_raised_text()) if cys_raised_type() else None

# Raises SystemExit(status). When nobody catches it, the program ends with that status, or prints a text to stderr and ends with status 1.
def exit(status=None) -> Never:
    if status is None: raise SystemExit()
    else: raise SystemExit(status)

struct Stdin:
    encoding: str = "utf-8"
    # The next line with its newline, "" at the end of the input.
    def readline(self) -> str:
        try:
            s = input()
            return s + "\n" if cys_input_ended() else s
        except EOFError: return ""
    def __iter__(self) -> Iterator[str]:
        while True:
            s = self.readline()
            if not s: return
            yield s
    def readlines(self) -> list[str]: return [s for s in self]
    def read(self) -> str: return "".join(self.readlines())
    def fileno(self) -> int: return 0
    def isatty(self) -> bool: return cys_isatty(0)
    def readable(self) -> bool: return True
    def reconfigure(self, encoding: str = "utf-8", errors: str = "strict"): pass

extern "sysout.h" def cyo_write(data: list[u8]) threadsafe
# sys.stdout.buffer: the same stream for bytes, in one order with print()
struct StdoutBytes:
    def write(self, data: list[u8]) -> int:
        cyo_write(data)
        return len(data)
    def flush(self): cy_out_flush()
struct Stdout:
    encoding: str = "utf-8"
    @property
    def buffer(self) -> StdoutBytes: return StdoutBytes()
    def write(self, text: str) -> int:
        print(text, end="")
        return len(text)
    def writelines(self, lines):
        for s in lines: print(s, end="")
    def flush(self): cy_out_flush()
    def fileno(self) -> int: return 1
    def isatty(self) -> bool: return cys_isatty(1)
    def writable(self) -> bool: return True
    # Everything is UTF-8 anyway.
    def reconfigure(self, encoding: str = "utf-8", errors: str = "strict", line_buffering: bool = False, write_through: bool = False): pass
struct Stderr:
    encoding: str = "utf-8"
    def write(self, text: str) -> int:
        eprint(text, end="")
        return len(text)
    def writelines(self, lines):
        for s in lines: eprint(s, end="")
    def flush(self): pass
    def fileno(self) -> int: return 2
    def isatty(self) -> bool: return cys_isatty(2)
    def writable(self) -> bool: return True
    def reconfigure(self, encoding: str = "utf-8", errors: str = "strict", line_buffering: bool = False, write_through: bool = False): pass

stdin = Stdin()
stdout = Stdout()
stderr = Stderr()
__stdin__ = stdin
__stdout__ = stdout
__stderr__ = stderr
