# Path names, like Python's os.path. Windows or POSIX rules apply, depending on the system the program runs on.
#
#     from os import path
#     path.join("data", "in.txt")       # data\in.txt on Windows, data/in.txt elsewhere
#     path.splitext("a/b.tar.gz")       # ("a/b.tar", ".gz")
#
extern def cys_platform() -> str threadsafe
extern def cys_exists(path: str) -> bool threadsafe
extern def cys_isfile(path: str) -> bool threadsafe
extern def cys_isdir(path: str) -> bool threadsafe
extern def cys_filesize(path: str) -> int threadsafe
extern def cys_stat(path: str, follow: bool, must: bool, numbers: list[int]) -> int threadsafe changes numbers
extern def cys_readlink(path: str) -> str threadsafe
extern def cys_finalpath(path: str) -> str threadsafe
extern def cys_cwd() -> str threadsafe
extern def cys_abspath(path: str) -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe

_WIN = cys_platform() == "windows"
_SEPS = "\\/" if _WIN else "/"
sep = "\\" if _WIN else "/"
pathsep = ";" if _WIN else ":"
curdir = "."
pardir = ".."
extsep = "."

def exists(path: str) -> bool: return cys_exists(path)
def isfile(path: str) -> bool: return cys_isfile(path)
def isdir(path: str) -> bool: return cys_isdir(path)
def getsize(path: str) -> int: return cys_filesize(path)

# The numbers of os.stat (of a link itself without `follow`): mode, inode, device, names, user, group, size, seconds of the times of access, change and creation, tag of
# a link, nanoseconds of the three times
def _stat(path: str, follow: bool = True) -> list[int]:
    v = [0] * 14
    cys_stat(path, follow, True, v)
    return v
# The same without an error: [] when there is nothing
def _look(path: str, follow: bool) -> list[int]:
    v = [0] * 14
    return v if cys_stat(path, follow, False, v) == 0 else []
# As a float, calculated as CPython does it
def _seconds(s: int, ns: int) -> float: return float(s) + 1e-9 * ns
# Unix time of the last modification, of the last access, and of the creation (elsewhere than on Windows: of the last change of the entry)
def getmtime(path: str) -> float:
    v = _stat(path)
    return _seconds(v[8], v[12])
def getatime(path: str) -> float:
    v = _stat(path)
    return _seconds(v[7], v[11])
def getctime(path: str) -> float:
    v = _stat(path)
    return _seconds(v[9], v[13])
# Is it the same file or directory? Not by its name. False when the system does not tell the numbers.
def _identical(a: list[int], b: list[int]) -> bool: return len(a) > 0 and len(b) > 0 and a[1] == b[1] and a[2] == b[2] and (a[1] != 0 or a[2] != 0)
def lexists(path: str) -> bool: return len(_look(path, False)) > 0
def _is_link(v: list[int]) -> bool: return len(v) > 0 and v[0] & 0o170000 == 0o120000
def islink(path: str) -> bool: return _is_link(_look(path, False))
# A directory of Windows that stands for another one
def isjunction(path: str) -> bool:
    v = _look(path, False)
    return len(v) > 0 and v[10] == 0xA0000003

def _is_sep(c: str) -> bool: return c == "/" or (_WIN and c == "\\")

# (drive, root, rest), for example ("C:", "\\", "a\\b"); on POSIX the drive is always empty.
def splitroot(path: str) -> (str, str, str):
    if not _WIN:
        if not path.startswith("/"): return ("", "", path)
        n = 2 if path.startswith("//") and not path.startswith("///") else 1
        return ("", path[:n], path[n:])
    if len(path) >= 2 and _is_sep(path[0]):
        if not _is_sep(path[1]): return ("", path[:1], path[1:])
        p = path.replace("/", "\\")             # \\server\share
        i = p.find("\\", 8 if p[:8].upper() == "\\\\?\\UNC\\" else 2)
        j = p.find("\\", i + 1) if i >= 0 else -1
        return (path[:j], path[j:j + 1], path[j + 1:]) if j >= 0 else (path, "", "")
    if len(path) >= 2 and path[1] == ":":
        n = 3 if len(path) > 2 and _is_sep(path[2]) else 2
        return (path[:2], path[2:n], path[n:])
    n = 1 if path and _is_sep(path[0]) else 0
    return ("", path[:n], path[n:])

def splitdrive(path: str) -> (str, str):
    drive, root, rest = splitroot(path)
    return (drive, root + rest)

def isabs(path: str) -> bool:
    drive, root, _ = splitroot(path)
    return root != "" or (drive.startswith("\\\\") or drive.startswith("//"))

def join(path: str, *parts: str) -> str:
    drive, root, r = splitroot(path)
    for p in parts:
        d, rt, rest = splitroot(p)
        if rt or (d and d.lower() != drive.lower()):    # absolute or on another drive: starts over
            if d or not drive: drive = d
            root, r = rt, rest
            continue
        if d: drive = d
        r = r + rest if not r or _is_sep(r[-1]) else r + sep + rest
    if r and not root and drive and not _is_sep(drive[-1]) and drive[-1] != ":":
        return drive + sep + r
    return drive + root + r

def split(path: str) -> (str, str):
    drive, root, rest = splitroot(path)
    i = max(rest.rfind("/"), rest.rfind("\\") if _WIN else -1) + 1
    head = rest[:i].rstrip(_SEPS)
    return (drive + root + (head if head or _WIN else rest[:i]), rest[i:])      # POSIX keeps "///"
def basename(path: str) -> str: return split(path)[1]
def dirname(path: str) -> str: return split(path)[0]

def splitext(path: str) -> (str, str):
    start = max(path.rfind("/"), path.rfind("\\") if _WIN else -1) + 1
    dot = path.rfind(".")
    if dot > start and path[start:dot].strip("."):      # leading dots do not start an extension
        return (path[:dot], path[dot:])
    return (path, "")

def normcase(path: str) -> str: return path.replace("/", "\\").lower() if _WIN else path

def normpath(path: str) -> str:
    drive, root, rest = splitroot(path.replace("/", "\\") if _WIN else path)
    out: list[str] = []
    for c in rest.split(sep):
        if c == "" or c == ".": continue
        if c != ".." or (not root and (not out or out[-1] == "..")): out.append(c)
        elif out: out.pop()
    r = drive + root + sep.join(out)
    return r if r else "."

def abspath(path: str) -> str: return cys_abspath(path if path else ".")
# The path without links. What does not exist is kept as it is written, and with strict=True an error.
def realpath(filename: str, *, strict: bool = False) -> str:
    if _WIN: return _real_windows(filename, strict)
    seen: dict[str, str?] = {}
    return abspath(_real_posix("", filename, strict, seen)[0])
# (path, was every link resolved?): walks from name to name; `seen` knows the links on the way, None: this one leads to itself
def _real_posix(path: str, rest: str, strict: bool, seen: dict[str, str?]) -> (str, bool):
    if rest.startswith("/"):
        path = "/"
        rest = rest[1:]
    while rest:
        name, _, rest = rest.partition("/")
        if name == "" or name == ".": continue
        if name == "..":
            if path:
                path, last = split(path)
                if last == "..": path = join(path, "..", "..")
            else: path = ".."
            continue
        new = join(path, name)
        v = _stat(new, False) if strict else _look(new, False)
        if not _is_link(v):
            path = new
            continue
        if new in seen:
            known = seen[new]
            if known is not None:
                path = known
                continue
            if strict: _stat(new)               # raises: too many levels of links
            return (join(new, rest), False)
        seen[new] = None
        path, ok = _real_posix(path, cys_readlink(new), strict, seen)
        if not ok: return (join(path, rest), False)
        seen[new] = path
    return (path, True)
def _real_windows(filename: str, strict: bool) -> str:
    p = normpath(filename)
    if normcase(p) == "nul": return "\\\\.\\NUL"
    prefixed = p.startswith("\\\\?\\")
    if not prefixed and not isabs(p): p = join(cys_cwd(), p)
    r = cys_finalpath(p)
    missing = r == ""
    if missing:
        if strict: _stat(p)
        r = _real_rest(p)
    if prefixed or not r.startswith("\\\\?\\"): return r
    s = "\\\\" + r[8:] if r.startswith("\\\\?\\UNC\\") else r[4:]
    again = cys_finalpath(s)
    return s if again == r or again == "" and missing else r
# The real path of the part that exists, and the rest behind it
def _real_rest(path: str) -> str:
    tail = ""
    p = path
    while p:
        r = cys_finalpath(p)
        if r == "":
            q = _followed(p)
            if q != p: r = q
        if r: return join(r, tail) if tail else r
        p, name = split(p)
        if p and not name: return p + tail
        tail = join(name, tail) if tail else name
    return tail
# Follows a link whose target does not exist
def _followed(path: str) -> str:
    seen: set[str] = set()
    p = path
    while normcase(p) not in seen:
        seen.add(normcase(p))
        old = p
        if not islink(p) and not isjunction(p): break
        try: p = cys_readlink(p)
        except OSError: break
        if not isabs(p): p = normpath(join(dirname(old), p))
    return p

def _parts(path: str) -> list[str]: return [c for c in splitroot(path)[2].split(sep) if c]

def relpath(path: str, start: str = ".") -> str:
    if not path: raise ValueError("no path specified")
    a, b = abspath(start), abspath(path)
    da, db = splitroot(a)[0], splitroot(b)[0]
    if normcase(da) != normcase(db): raise ValueError(f"path is on mount {db!r}, start on mount {da!r}")
    xs, ys = _parts(a), _parts(b)
    i = 0
    while i < len(xs) and i < len(ys) and normcase(xs[i]) == normcase(ys[i]): i += 1
    r = [".."] * (len(xs) - i) + ys[i:]
    return sep.join(r) if r else "."

def commonprefix(paths: list[str]) -> str:
    if not paths: return ""
    a, b = min(paths), max(paths)
    i = 0
    while i < len(a) and i < len(b) and a[i] == b[i]: i += 1
    return a[:i]

def commonpath(paths: list[str]) -> str:
    if not paths: raise ValueError("commonpath() arg is an empty sequence")
    drive, root, _ = splitroot(paths[0].replace("/", sep))
    best = [c for c in _parts(paths[0].replace("/", sep)) if c != "."]
    for p in paths[1:]:
        p = p.replace("/", sep)
        d, r, _ = splitroot(p)
        if normcase(d) != normcase(drive): raise ValueError("Paths don't have the same drive")
        if r != root: raise ValueError("Can't mix absolute and relative paths")
        ps = [c for c in _parts(p) if c != "."]
        i = 0
        while i < len(best) and i < len(ps) and normcase(best[i]) == normcase(ps[i]): i += 1
        best = best[:i]
    return drive + root + sep.join(best)

# "~" and "~/x" become the home directory; "~user" is left alone.
def expanduser(path: str) -> str:
    if path != "~" and not (path.startswith("~") and _is_sep(path[1])): return path
    home = cys_getenv("USERPROFILE" if _WIN else "HOME")
    return path if home is None else (home if len(home) == 1 else home.rstrip(_SEPS)) + path[1:]

# Replaces $NAME and ${NAME}, on Windows also %NAME%; unknown variables stay as they are.
def expandvars(path: str) -> str:
    if "$" not in path and "%" not in path: return path
    out: list[str] = []
    i = 0
    n = len(path)
    while i < n:
        c = path[i]
        j = i + 1
        name = ""
        if c == "$" and j < n and path[j] == "{":
            e = path.find("}", j)
            if e > 0:
                name = path[j + 1:e]
                j = e + 1
        elif c == "$":
            while j < n and (path[j].isalnum() or path[j] == "_"): j += 1
            name = path[i + 1:j]
        elif c == "%" and _WIN:
            e = path.find("%", j)
            if e > 0:
                name = path[j:e]
                j = e + 1
        out.append((cys_getenv(name) if name else None) ?? path[i:j])
        i = j
    return "".join(out)

# Are both the same file or directory, also through links and other names?
def samefile(f1: str, f2: str) -> bool:
    a, b = _stat(f1), _stat(f2)
    return a[1] == b[1] and a[2] == b[2]
def ismount(path: str) -> bool:
    if _WIN:
        drive, root, rest = splitroot(abspath(path))
        return root != "" and rest == ""
    a = _look(path, False)
    if not a or _is_link(a): return False
    b = _look(realpath(join(path, "..")), False)
    return len(b) > 0 and (a[2] != b[2] or a[1] == b[1])
altsep = "/" if _WIN else None
devnull = "nul" if _WIN else "/dev/null"
