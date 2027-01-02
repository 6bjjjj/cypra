# Copying, moving and deleting whole files and trees, like Python's shutil.
#
#     shutil.copy("a.txt", "backup")                        # a directory or a file name
#     shutil.copytree("src", "dst", ignore=shutil.ignore_patterns("*.tmp", ".git"))
#     shutil.rmtree("build", ignore_errors=True)
#
# copyfile() copies the content, copy() the permissions, too, and copy2() also the times. Differences from Python: rmtree() has no onerror=; archives are made and
# unpacked with the modules zipfile and gzip.

import glob as _glob
import os as _os
import os.path as path

extern def cys_platform() -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe
extern def cys_exists(path: str) -> bool threadsafe
extern def cys_isfile(path: str) -> bool threadsafe
extern def cys_isdir(path: str) -> bool threadsafe
extern def cys_listdir(path: str) -> list[str] threadsafe
extern def cys_mkdir(path: str, parents: bool) threadsafe
extern def cys_remove(path: str) threadsafe
extern def cys_rmdir(path: str) threadsafe
extern def cys_disk(path: str, free: bool) -> int threadsafe
extern def cys_copyfile(src: str, dst: str, link: bool) -> bool threadsafe
extern def cys_streams(path: str) -> list[str] threadsafe

_WIN = cys_platform() == "windows"

class Error(OSError): pass
class SameFileError(Error): pass
class SpecialFileError(OSError): pass

def _same(a: str, b: str) -> bool: return cys_exists(a) and cys_exists(b) and path.samefile(a, b)
# The content only. With follow_symlinks=False a link is copied as a link.
def copyfile(src: str, dst: str, *, follow_symlinks: bool = True) -> str:
    if _same(src, dst): raise SameFileError(f"{src!r} and {dst!r} are the same file")
    for p in [src, dst]:
        v = path._look(p, True)
        if v and v[0] & 0o170000 == 0o010000: raise SpecialFileError(f"`{p}` is a named pipe")
    if not follow_symlinks and path.islink(src):
        _os.symlink(_os.readlink(src), dst)
        return dst
    with open(src, "rb") as a:
        try:
            with open(dst, "wb") as b:
                while True:
                    part = a.read(1 << 20)
                    if not part: break
                    b.write(part)
        except IsADirectoryError as e:
            if cys_exists(dst): raise e
            raise FileNotFoundError(f"Directory does not exist: {dst}")
    return dst
# The permissions
def copymode(src: str, dst: str, *, follow_symlinks: bool = True):
    if not follow_symlinks and path.islink(src) and path.islink(dst): return        # links have none of their own
    _os.chmod(_led_to(dst), _os.stat(src).st_mode & 0o7777)
# Windows changes the permissions of a link itself: the file that it leads to is meant
def _led_to(p: str) -> str: return path.realpath(p) if _WIN and path.islink(p) else p
# The permissions and the times
def copystat(src: str, dst: str, *, follow_symlinks: bool = True):
    follow = follow_symlinks or not (path.islink(src) and path.islink(dst))
    v = path._stat(src, follow)
    _os._same_times(dst, v, follow)
    if follow: _os.chmod(_led_to(dst), v[0] & 0o7777)
def _target(src: str, dst: str) -> str: return path.join(dst, path.basename(src)) if cys_isdir(dst) else dst
# Copies a file to a file or into a directory and returns the new path.
def copy(src: str, dst: str, *, follow_symlinks: bool = True) -> str:
    to = _target(src, dst)
    copyfile(src, to, follow_symlinks=follow_symlinks)
    copymode(src, to, follow_symlinks=follow_symlinks)
    return to
# On Windows the system copies, with the attributes and the further streams that a file may have (":Zone.Identifier" of a download). Where it refuses, a hidden target for
# example, the parts are copied one by one.
def copy2(src: str, dst: str, *, follow_symlinks: bool = True) -> str:
    to = _target(src, dst)
    if _WIN and cys_copyfile(src, to, not follow_symlinks): return to
    copyfile(src, to, follow_symlinks=follow_symlinks)
    if _WIN and (follow_symlinks or not path.islink(src)):
        a, b = path.abspath(src), path.abspath(to)
        for s in cys_streams(a):
            try: copyfile(a + s, b + s)
            except OSError: pass                                # a disk without streams; move() looks whether all has arrived
    copystat(src, to, follow_symlinks=follow_symlinks)
    return to

# For copytree(ignore=...): skips names that match one of the wildcards.
def ignore_patterns(*patterns: str) -> fn(str, list[str]) -> list[str]:
    return lambda dir, names: [n for n in names if any(_glob.fnmatch(n, p) for p in patterns)]

# Copies a directory with everything in it. ignore(directory, names) returns the names to leave out. symlinks=True copies links as links, else what they lead to is copied.
# What cannot be copied is told at the end, in one Error. copy_function(src, dst) copies a file, normally copy2(); what it returns does not matter.
struct _Copy2: pass
def copytree(src: str, dst: str, symlinks: bool = False, ignore: (fn(str, list[str]) -> list[str])? = None, copy_function=_Copy2(),
        ignore_dangling_symlinks: bool = False, dirs_exist_ok: bool = False) -> str:
    names = cys_listdir(src)
    skip = ignore(src, names) if ignore is not None else []
    _os.makedirs(dst, exist_ok=dirs_exist_ok)
    wrong: list[str] = []
    for n in names:
        if n in skip: continue
        a, b = path.join(src, n), path.join(dst, n)
        try:
            if path.islink(a):
                to = _os.readlink(a)
                if symlinks:
                    _os.symlink(to, b)
                    copystat(a, b, follow_symlinks=False)
                    continue
                if ignore_dangling_symlinks and not cys_exists(to): continue
            if cys_isdir(a):
                try: copytree(a, b, symlinks, ignore, copy_function, ignore_dangling_symlinks, dirs_exist_ok)
                except Error as e: wrong.append(e.message[1:-1])            # what was wrong in there is a list already
            else: _copy_with(copy_function, a, b)
        except OSError as e: wrong.append(f"({a!r}, {b!r}, {e.message!r})")
    try: copystat(src, dst)
    except OSError as e:
        if not _WIN: wrong.append(f"({src!r}, {dst!r}, {e.message!r})")
    if wrong: raise Error("[" + ", ".join(wrong) + "]")
    return dst

def _copy_with(copy_function, src: str, dst: str):
    if isinstance(copy_function, _Copy2): copy2(src, dst)
    else: copy_function(src, dst)

# Deletes a directory tree. A link inside it is deleted, not what it points to; `path` itself must not be a link.
def rmtree(path: str, ignore_errors: bool = False):
    try:
        if _is_link(path):
            if not _WIN: _os.stat(path)                         # CPython opens it there: a link to nowhere is a missing file
            raise OSError("Cannot call rmtree on a symbolic link")
        cys_listdir(path)                                       # raises the right error
    except OSError as e:
        if ignore_errors: return
        raise e
    _remove_all(path, ignore_errors)
def _is_link(p: str) -> bool: return path.islink(p) or path.isjunction(p)
def _remove_all(top: str, ignore: bool):
    try:
        for n in cys_listdir(top):
            p = path.join(top, n)
            if cys_isdir(p) and not _is_link(p): _remove_all(p, ignore)
            else:
                try: cys_remove(p)
                except OSError as e:
                    if not ignore: raise e
        cys_rmdir(top)
    except OSError as e:
        if not ignore: raise e

# Moves a file, a link or a tree to a new name or into an existing directory, also to another drive. Returns the new path. The source is deleted only when all of it has
# arrived.
def move(src: str, dst: str, copy_function=_Copy2()) -> str:
    to = dst
    if cys_isdir(dst):
        if _same(src, dst) and not path.islink(src):
            _os.rename(src, dst)                                # only the case of the letters may change
            return dst
        to = path.join(dst, path.basename(src.rstrip("/" + path.sep)))
        if cys_exists(to): raise Error(f"Destination path {to!r} already exists")
    try:
        # between two drives Windows would copy and delete by itself, and lose the streams that the other drive cannot hold
        if _WIN and _drive(src) != _drive(to): raise OSError("another drive")
        _os.rename(src, to)
    except OSError:                                             # it cannot be done, and the copy says why
        if path.islink(src):
            _os.symlink(_os.readlink(src), to)
            _os.unlink(src)
        elif cys_isdir(src):
            if _inside(src, dst): raise Error(f"Cannot move a directory {src!r} into itself {dst!r}.")
            copytree(src, to, symlinks=True, copy_function=copy_function)
            if isinstance(copy_function, _Copy2): _all_there(src, to)
            rmtree(src)
        else:
            _copy_with(copy_function, src, to)
            if isinstance(copy_function, _Copy2): _all_there(src, to)
            _os.unlink(src)
    return to
def _drive(p: str) -> str: return path.normcase(path.splitdrive(path.abspath(p))[0])
# Is `dst` in the directory `src`, or that directory itself? Asked for every directory above it, links followed, and not by the names: "Box" and "box" are one on Windows.
def _inside(src: str, dst: str) -> bool:
    top = path._look(src, True)
    p = path.realpath(dst)
    a = path.normcase(path.realpath(src))
    while True:
        if path.normcase(p) == a or path._identical(top, path._look(p, True)): return True
        up = path.dirname(p)
        if up == p: return False
        p = up
# Raises Error when a further stream of a file or directory (Windows) is missing in the copy
def _all_there(src: str, dst: str):
    if not _WIN: return
    have = cys_streams(path.abspath(dst))
    for s in cys_streams(path.abspath(src)):
        if s not in have: raise Error(f"The stream {s!r} of {src!r} could not be copied to {dst!r}; {src!r} is not deleted")
    if cys_isdir(src) and not _is_link(src):
        for n in cys_listdir(src): _all_there(path.join(src, n), path.join(dst, n))

# The full path of a program that is found in PATH, or None.
def which(cmd: str, path_list: str? = None) -> str?:
    exts = [""]
    if _WIN:
        known = (cys_getenv("PATHEXT") ?? ".COM;.EXE;.BAT;.CMD").split(";")
        has = any(cmd.lower().endswith(e.lower()) for e in known if e)
        exts = [""] if has else [e.lower() for e in known if e]
    dirs = [""] if path.dirname(cmd) else (path_list ?? cys_getenv("PATH") ?? "").split(path.pathsep)
    for d in dirs:
        for e in exts:
            p = path.join(d.strip("\""), cmd + e) if d else cmd + e
            if (d or path.dirname(cmd)) and cys_isfile(p): return p
    return None

struct terminal_size:
    columns: int
    lines: int
    def __getitem__(self, i: int) -> int: return [self.columns, self.lines][i]
    def __iter__(self) -> list[int]: return [self.columns, self.lines]
    def __repr__(self) -> str: return f"os.terminal_size(columns={self.columns}, lines={self.lines})"
# Size of the terminal as given by COLUMNS and LINES, or `fallback`
def get_terminal_size(fallback: (int, int) = (80, 24)) -> terminal_size:
    c, l = cys_getenv("COLUMNS") ?? "", cys_getenv("LINES") ?? ""
    return terminal_size(int(c) if c.isdigit() and int(c) > 0 else fallback[0], int(l) if l.isdigit() and int(l) > 0 else fallback[1])

struct _Usage:
    total: int
    used: int
    free: int
# Bytes of the disk that holds the path
def disk_usage(path: str) -> _Usage:
    all, free = cys_disk(path, False), cys_disk(path, True)
    return _Usage(all, all - free, free)
# Copies from one open file or stream to another
def copyfileobj(fsrc, fdst, length: int = 65536):
    while True:
        data = fsrc.read(length)
        if not data: return
        fdst.write(data)
