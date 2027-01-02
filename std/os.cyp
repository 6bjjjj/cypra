# Files, directories, environment and process, like Python's os.
#
#     for name in os.listdir("src"): print(os.path.join("src", name), os.path.getsize(os.path.join("src", name)))
#     os.makedirs("out/a/b", exist_ok=True)
#     home = os.environ.get("HOME", "")
#
# Differences from Python: there are no file descriptors (use open) and no fork or
# exec (use subprocess). A path may be a pathlib.Path everywhere.

import os.path as path
import subprocess as _sub, io as _io

extern def cys_platform() -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe
extern def cys_setenv(name: str, value: str?) threadsafe
extern def cys_environ() -> list[str] threadsafe
extern def cys_cwd() -> str threadsafe
extern def cys_chdir(path: str) threadsafe
extern def cys_pid() -> int threadsafe
extern def cys_ppid() -> int threadsafe
extern def cys_cpu_time() -> int threadsafe
extern def cys_chmod(path: str, mode: int) threadsafe
extern def cys_writable(path: str) -> bool threadsafe
extern def cys_hostname() -> str threadsafe
extern def cys_os_version() -> str threadsafe
extern def cys_machine() -> str threadsafe
extern def cys_exit_now(code: int) threadsafe
extern def cys_cpu_count(every: bool) -> int threadsafe
extern def cys_listdir(path: str) -> list[str] threadsafe
extern def cys_mkdir(path: str, parents: bool) threadsafe
extern def cys_remove(path: str) threadsafe
extern def cys_rmdir(path: str) threadsafe
extern def cys_rename(src: str, dst: str, replace: bool) threadsafe
extern def cys_random_u64() -> int threadsafe
extern def cys_exists(path: str) -> bool threadsafe
extern def cys_isfile(path: str) -> bool threadsafe
extern def cys_isdir(path: str) -> bool threadsafe
extern def cys_readlink(path: str) -> str threadsafe
extern def cys_link(target: str, path: str, symbolic: bool, dir: bool) threadsafe
extern def cys_utime(path: str, times: list[int], follow: bool) threadsafe

name = "nt" if cys_platform() == "windows" else "posix"
sep = "\\" if name == "nt" else "/"
pathsep = ";" if name == "nt" else ":"
linesep = "\r\n" if name == "nt" else "\n"
devnull = "nul" if name == "nt" else "/dev/null"
curdir = "."
pardir = ".."
extsep = "."
altsep = "/" if name == "nt" else None
SEEK_SET = 0
SEEK_CUR = 1
SEEK_END = 2
F_OK = 0
R_OK = 4
W_OK = 2
X_OK = 1
EX_OK = 0
type error = OSError

# The environment as a mapping: os.environ["PATH"], "X" in os.environ, os.environ["X"] = "1", del os.environ["X"].
struct Environ:
    def __getitem__(self, key: str) -> str:
        v = cys_getenv(key)
        if v is None: raise KeyError(key)
        return v
    def __setitem__(self, key: str, value: str): cys_setenv(key, value)
    def __delitem__(self, key: str):
        if cys_getenv(key) is None: raise KeyError(key)
        cys_setenv(key, None)
    def __contains__(self, key: str) -> bool: return cys_getenv(key) is not None
    def __len__(self) -> int: return len(cys_environ())
    def __iter__(self) -> Iterator[str]:
        for k in cys_environ(): yield k
    # `str?` without a default, `str` with one.
    def get[D](self, key: str, default: D = None): return cys_getenv(key) ?? default
    def pop[D](self, key: str, default: D = None):
        v = cys_getenv(key)
        cys_setenv(key, None)
        return v ?? default
    def setdefault(self, key: str, value: str) -> str:
        if key not in self: self[key] = value
        return self[key]
    def keys(self) -> list[str]: return cys_environ()
    def items(self) -> list[(str, str)]: return [(k, cys_getenv(k) ?? "") for k in cys_environ()]
    def copy(self) -> dict[str, str]: return {k: v for k, v in self.items()}
    def __repr__(self) -> str: return f"environ({self.copy()})"
environ = Environ()

# `str?` without a default, `str` with one.
def getenv[D](key: str, default: D = None): return cys_getenv(key) ?? default
def putenv(key: str, value: str): cys_setenv(key, value)
def unsetenv(key: str): cys_setenv(key, None)

def getcwd() -> str: return cys_cwd()
def chdir(path: str): cys_chdir(path)
def getpid() -> int: return cys_pid()
def getppid() -> int: return cys_ppid()
def getlogin() -> str: return cys_getenv("USERNAME") ?? cys_getenv("USER") ?? cys_getenv("LOGNAME") ?? ""
def getcwdb() -> list[u8]: return cys_cwd().encode()
# May the file be read, written (W_OK) or does it exist (F_OK)?
def access(path: str, mode: int) -> bool: return cys_exists(path) and (mode & W_OK == 0 or cys_writable(path))
def chmod(path: str, mode: int): cys_chmod(path, mode)
# For the -1 of tempfile.mkstemp()
def close(fd: int): pass
# The path of a str or pathlib.Path as str, bytes as they are
def fspath(path):
    if isinstance(path, (str, list[u8])): return path
    else: return path.__fspath__()
def fsencode(filename) -> list[u8]:
    if isinstance(filename, list[u8]): return filename
    else: return str(filename).encode()
def fsdecode(filename) -> str:
    if isinstance(filename, list[u8]): return filename.decode()
    else: return str(filename)
def strerror(code: int) -> str:
    known = {2: "No such file or directory", 13: "Permission denied", 17: "File exists", 20: "Not a directory", 21: "Is a directory", 22: "Invalid argument", 24: "Too many open files", 28: "No space left on device", 32: "Broken pipe"}
    return known.get(code, "Unknown error")
struct terminal_size:
    columns: int
    lines: int
    def __getitem__(self, i: int) -> int: return [self.columns, self.lines][i]
    def __iter__(self) -> list[int]: return [self.columns, self.lines]
def get_terminal_size(fd: int = 1) -> terminal_size:
    n = cys_getenv("COLUMNS") ?? ""
    k = cys_getenv("LINES") ?? ""
    return terminal_size(int(n) if n.isdigit() else 80, int(k) if k.isdigit() else 24)
struct uname_result:
    sysname: str
    nodename: str
    release: str
    version: str
    machine: str
def uname() -> uname_result: return uname_result({"windows": "Windows", "macos": "Darwin"}.get(cys_platform(), "Linux"), cys_hostname(), cys_os_version(), cys_os_version(), cys_machine())
struct times_result:
    user: float
    system: float
    children_user: float
    children_system: float
    elapsed: float
def times() -> times_result: return times_result(cys_cpu_time() / 1e9, 0.0, 0.0, 0.0, 0.0)
# Ends the program at once: no finally blocks, no atexit functions, and what is still in the buffers of files is lost.
def _exit(n: int): cys_exit_now(n)
def abort(): cys_exit_now(3)

# Names in a directory, in the order of the system.
def listdir(path: str = ".") -> list[str]: return cys_listdir(path)
def mkdir(path: str, mode: int = 511):
    cys_mkdir(path, False)
    _narrow(path, mode)
# A new directory has all rights that the umask leaves; with mode=0o700 the others go. (Windows has no such rights.)
def _narrow(path: str, mode: int):
    if mode & 0o777 != 0o777 and name != "nt": cys_chmod(path, _path_stat(path, True)[0] & (0o7000 | mode & 0o777))
# Makes a directory and the missing ones above it.
def makedirs(path: str, mode: int = 511, exist_ok: bool = False):
    if cys_exists(path) and not (exist_ok and cys_isdir(path)): raise FileExistsError(f"[Errno 17] File exists: {path!r}")
    if not cys_exists(path):
        cys_mkdir(path, True)
        _narrow(path, mode)
def remove(path: str): cys_remove(path)
def unlink(path: str): cys_remove(path)
def rmdir(path: str): cys_rmdir(path)
# Removes an empty directory and then the parents that have become empty.
def removedirs(name: str):
    cys_rmdir(name)
    head = path.dirname(name.rstrip("/" + sep))
    while head and path.basename(head):
        try: cys_rmdir(head)
        except OSError: break
        head = path.dirname(head)
# Renames or moves. An existing file `dst` is replaced by replace(), and by rename() elsewhere than on Windows, where that is a FileExistsError.
def rename(src: str, dst: str): cys_rename(src, dst, False)
def replace(src: str, dst: str): cys_rename(src, dst, True)
# Like rename(), but missing directories of the target are made and those of the source that became empty are removed.
def renames(old: str, new: str):
    head = path.dirname(new)
    if head and not cys_exists(head): cys_mkdir(head, True)
    rename(old, new)
    if path.dirname(old):
        try: removedirs(path.dirname(old))
        except OSError: pass

# What the system knows about a file; as in Python it is also a tuple of the first ten numbers
struct stat_result:
    st_mode: int
    st_ino: int
    st_dev: int
    st_nlink: int
    st_uid: int
    st_gid: int
    st_size: int
    _access: int                # seconds and nanoseconds: in one number they end in the year 2262
    _access_ns: int
    _change: int
    _change_ns: int
    _creation: int
    _creation_ns: int
    st_reparse_tag: int         # Windows: the kind of a link
    @property
    def st_atime(self) -> float: return path._seconds(self._access, self._access_ns)
    @property
    def st_mtime(self) -> float: return path._seconds(self._change, self._change_ns)
    @property
    def st_ctime(self) -> float: return path._seconds(self._creation, self._creation_ns)
    @property
    def st_atime_ns(self) -> int: return self._access * 1_000_000_000 + self._access_ns
    @property
    def st_mtime_ns(self) -> int: return self._change * 1_000_000_000 + self._change_ns
    @property
    def st_ctime_ns(self) -> int: return self._creation * 1_000_000_000 + self._creation_ns
    def _ten(self) -> list[int]: return [self.st_mode, self.st_ino, self.st_dev, self.st_nlink, self.st_uid, self.st_gid, self.st_size, self._access, self._change, self._creation]
    def __getitem__(self, i: int) -> int: return self._ten()[i]
    def __len__(self) -> int: return 10
    def __iter__(self) -> list[int]: return self._ten()
    def __repr__(self) -> str:
        v = self._ten()
        names = ["st_mode", "st_ino", "st_dev", "st_nlink", "st_uid", "st_gid", "st_size", "st_atime", "st_mtime", "st_ctime"]
        return "os.stat_result(" + ", ".join([f"{names[i]}={v[i]}" for i in range(10)]) + ")"
def stat(path: str, *, follow_symlinks: bool = True) -> stat_result:
    v = _path_stat(path, follow_symlinks)
    mode = v[0]
    if name == "nt" and mode & 0o170000 == 0o100000 and any(path.lower().endswith(e) for e in [".exe", ".bat", ".cmd", ".com"]): mode |= 0o111
    return stat_result(mode, v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[11], v[8], v[12], v[9], v[13], v[10])
def lstat(path: str) -> stat_result: return stat(path, follow_symlinks=False)
def _path_stat(p: str, follow: bool) -> list[int]: return path._stat(p, follow)

# Where a link leads to, as it is written in it
def readlink(path: str) -> str: return cys_readlink(path)
# Makes `dst` a link that leads to `src`, which need not exist. Windows allows it to administrators and in the developer mode.
def symlink(src: str, dst: str, target_is_directory: bool = False):
    cys_link(src, dst, True, target_is_directory or name == "nt" and cys_isdir(path.join(path.dirname(dst), src)))
# Another name for the same file
def link(src: str, dst: str): cys_link(src, dst, False, False)
# Sets the times of access and of change: times=(atime, mtime) in seconds, ns=(atime, mtime) in nanoseconds, or to now
def utime(path: str, times: (float, float)? = None, *, ns: (int, int)? = None, follow_symlinks: bool = True):
    if times is not None and ns is not None: raise ValueError("utime: you may specify either 'times' or 'ns' but not both")
    at: list[int] = []
    if ns is not None: at = [ns[0] // 1_000_000_000, ns[0] % 1_000_000_000, ns[1] // 1_000_000_000, ns[1] % 1_000_000_000]
    elif times is not None: at = _split_time(times[0]) + _split_time(times[1])
    cys_utime(path, at, follow_symlinks)
# Seconds and nanoseconds, rounded down as CPython does it
def _split_time(t: float) -> list[int]:
    s = int(t)
    x = (t - s) * 1e9
    k = int(x)
    if x < k: k -= 1
    if k < 0: return [s - 1, k + 1_000_000_000]
    return [s + 1, k - 1_000_000_000] if k >= 1_000_000_000 else [s, k]
# The times of another file, given as path._stat() tells them
def _same_times(path: str, v: list[int], follow: bool): cys_utime(path, [v[7], v[11], v[8], v[12]], follow)

class DirEntry:
    name: str
    path: str
    def is_file(self, *, follow_symlinks: bool = True) -> bool: return self._kind(follow_symlinks) == 0o100000
    def is_dir(self, *, follow_symlinks: bool = True) -> bool: return self._kind(follow_symlinks) == 0o040000
    def is_symlink(self) -> bool: return self._kind(False) == 0o120000
    def is_junction(self) -> bool: return _is_junction(self.path)
    def inode(self) -> int: return lstat(self.path).st_ino
    def stat(self, *, follow_symlinks: bool = True) -> stat_result: return stat(self.path, follow_symlinks=follow_symlinks)
    def __fspath__(self) -> str: return self.path
    def __repr__(self) -> str: return f"<DirEntry {self.name!r}>"
    # As in Python a link that leads nowhere is no error here, but one that cannot be followed is
    def _kind(self, follow: bool) -> int:
        try: return _path_stat(self.path, follow)[0] & 0o170000
        except FileNotFoundError: return 0
def _is_junction(p: str) -> bool: return path.isjunction(p)
# The entries of a directory: `for e in os.scandir(d)` and `with os.scandir(d) as entries`
# Every entry comes once, also when several loops take from it.
class _ScandirIterator:
    _entries: list[DirEntry]
    _at: int = 0
    def __iter__(self) -> Iterator[DirEntry]:
        while self._at < len(self._entries):
            self._at += 1
            yield self._entries[self._at - 1]
    def __next__(self) -> DirEntry:
        if self._at >= len(self._entries): raise StopIteration()
        self._at += 1
        return self._entries[self._at - 1]
    def __enter__(self) -> _ScandirIterator: return self
    def __exit__(self): self.close()
    def close(self): self._at = len(self._entries)
def scandir(path: str = ".") -> _ScandirIterator: return _ScandirIterator(_entries_of(path))
def _entries_of(top: str) -> list[DirEntry]: return [DirEntry(n, path.join(top, n)) for n in cys_listdir(top)]

# Yields (directory, subdirectory names, file names) for the whole tree. With topdown the caller may shorten or reorder the list of subdirectories to steer
# the walk. A link to a directory is one of the subdirectories, but it is walked into only with followlinks. onerror gets the OSError of what cannot be read.
def walk(top: str, topdown: bool = True, onerror: (fn(OSError) -> None)? = None, followlinks: bool = False) -> Iterator[(str, list[str], list[str])]:
    dirs: list[str] = []
    files: list[str] = []
    try:
        for n in cys_listdir(top):
            if cys_isdir(path.join(top, n)): dirs.append(n)
            else: files.append(n)
    except OSError as e:
        if onerror is not None: onerror(e)
        return
    if topdown: yield (top, dirs, files)
    for d in dirs:
        p = path.join(top, d)
        if not followlinks and path.islink(p): continue
        for x in walk(p, topdown, onerror, followlinks): yield x
    if not topdown: yield (top, dirs, files)

# Runs a command line in the system's shell, prints its output when it has ended and returns the exit code.
def popen(cmd: str, mode: str = "r") -> _io.StringIO: return _io.StringIO(_sub.shell(cmd).stdout)
def system(command: str) -> int: return _sub.run(command, shell=True).returncode

# n random bytes from the system's secure generator.
def urandom(n: int) -> list[u8]:
    if n < 0: raise ValueError("negative argument not allowed")
    out: list[u8] = []
    out.reserve(n)
    v = 0
    for i in range(n):
        if i % 8 == 0: v = cys_random_u64()
        out.append(u8(v & 255))
        v >>= 8
    return out

# Number of logical processors, and of those that this process may use; None when the system does not tell. The threads of a parallel
# loop are limited by the variable CYPRA_THREADS of the environment, which counts for neither of them.
def cpu_count() -> int?: return _some_cpus(cys_cpu_count(True))
def process_cpu_count() -> int?: return _some_cpus(cys_cpu_count(False))
def _some_cpus(n: int) -> int?: return n if n > 0 else None
