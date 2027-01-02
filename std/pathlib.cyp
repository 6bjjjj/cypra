# Paths as objects, like Python's pathlib.
#
#     from pathlib import Path
#     folder = Path("data") / "raw"
#     folder.mkdir(parents=True, exist_ok=True)
#     (folder / "a.txt").write_text("hello\n")
#     for p in sorted(folder.glob("*.txt")): print(p.name, p.stem, p.suffix, p.read_text())
#     print(Path(__file__).parent, Path.home(), Path.cwd())
#
# A Path is accepted wherever the library takes a path as a str: open(p), os.path.exists(p), shutil.copy(p, q). It follows the rules
# of the system the program runs on; PurePath, PosixPath and WindowsPath are other names of the same class.
# Path() takes up to five parts. mode= is accepted and ignored. as_uri() and full_match() exist, owner(), group() and lchmod() do not.

import os.path as _path, os as _os, glob as _glob

extern def cys_exists(path: str) -> bool threadsafe
extern def cys_isfile(path: str) -> bool threadsafe
extern def cys_isdir(path: str) -> bool threadsafe
extern def cys_listdir(path: str) -> list[str] threadsafe
extern def cys_mkdir(path: str, parents: bool) threadsafe
extern def cys_remove(path: str) threadsafe
extern def cys_rmdir(path: str) threadsafe
extern def cys_abspath(path: str) -> str threadsafe
extern def cys_tempdir() -> str threadsafe

_WIN = _os.name == "nt"
_SEP = _os.sep

# Without ".", empty parts and separators at the end; "/" becomes "\" on Windows
def _clean(text: str) -> str:
    drive, root, tail = _path.splitroot(text.replace("/", "\\") if _WIN else text)
    s = drive + root + _SEP.join([p for p in tail.split(_SEP) if p and p != "."])
    return s if s else "."
def _joined(a: str, b: str) -> str:
    if not a or a == ".": return b
    return _path.join(a, b) if b else a
def _text(x) -> str:
    if isinstance(x, str): return x
    elif isinstance(x, Path): return x._s
    else: return str(x)

struct Path:
    _s: str
    def __init__(self, first="", second="", third="", fourth="", fifth=""):
        s = _text(first)
        for p in [_text(second), _text(third), _text(fourth), _text(fifth)]: s = _joined(s, p)
        self._s = _clean(s)
    @staticmethod
    def cwd() -> Path: return Path(_os.getcwd())
    @staticmethod
    def home() -> Path: return Path(_path.expanduser("~"))
    def __str__(self) -> str: return self._s
    def __repr__(self) -> str: return f"{'WindowsPath' if _WIN else 'PosixPath'}({self.as_posix()!r})"
    def __fspath__(self) -> str: return self._s
    def __format__(self, spec: str) -> str: return f"{self._s:{spec}}"
    def _key(self) -> str: return self._s.lower() if _WIN else self._s
    def __eq__(self, o) -> bool:
        if isinstance(o, Path): return self._key() == o._key()
        else: return False
    def __hash__(self) -> int: return hash(self._key())
    def __lt__(self, o: Path) -> bool: return [p.lower() if _WIN else p for p in self._parts()] < [p.lower() if _WIN else p for p in o._parts()]
    def __truediv__(self, o) -> Path: return Path(_joined(self._s, _text(o)))
    def __rtruediv__(self, o) -> Path: return Path(_joined(_text(o), self._s))
    def joinpath(self, *parts: str) -> Path:
        s = self._s
        for p in parts: s = _joined(s, p)
        return Path(s)

    # ------------------------------------------------------------ the text of the path

    @property
    def drive(self) -> str: return _path.splitroot(self._s)[0]
    @property
    def root(self) -> str: return _path.splitroot(self._s)[1]
    @property
    def anchor(self) -> str: return self.drive + self.root
    def _parts(self) -> list[str]:
        drive, root, tail = _path.splitroot(self._s)
        out = [p for p in tail.split(_SEP) if p and p != "."]
        return [drive + root] + out if drive + root else out
    @property
    def parts(self) -> tuple[str, ...]: return tuple(self._parts())
    @property
    def parent(self) -> Path:
        p = self._parts()
        if len(p) <= 1: return self if self.anchor else Path(".")
        return Path(p[0] + _SEP.join(p[1:-1]) if self.anchor else _SEP.join(p[:-1]))
    @property
    def parents(self) -> list[Path]:
        out: list[Path] = []
        p = self
        while True:
            q = p.parent
            if q._s == p._s: return out
            out.append(q)
            p = q
    @property
    def name(self) -> str:
        p = self._parts()
        return p[-1] if len(p) > (1 if self.anchor else 0) else ""
    @property
    def suffix(self) -> str:
        n = self.name
        i = n.rfind(".")
        return n[i:] if 0 < i < len(n) - 1 else ""
    @property
    def suffixes(self) -> list[str]:
        n = self.name
        if n.endswith("."): return []
        return ["." + s for s in n.lstrip(".").split(".")[1:]]
    @property
    def stem(self) -> str: return self.name.removesuffix(self.suffix)
    def as_posix(self) -> str: return self._s.replace("\\", "/") if _WIN else self._s
    def as_uri(self) -> str:
        if not self.is_absolute(): raise ValueError("relative path can't be expressed as a file URI")
        out = "file://" + ("/" if _WIN and self.drive[1:2] == ":" else "")
        for b in self.as_posix().encode():
            c = chr(int(b))
            out += c if c.isalnum() and b < 128 or c in "/:-._~" else f"%{int(b):02X}"
        return out
    def is_absolute(self) -> bool: return self.root != "" and (self.drive != "" or not _WIN)
    def is_reserved(self) -> bool: return False
    def is_relative_to(self, other) -> bool: return self._below(Path(_text(other))) is not None
    def relative_to(self, other, walk_up: bool = False) -> Path:
        o = Path(_text(other))
        r = self._below(o)
        if r is not None: return r
        if walk_up and self.anchor.lower() == o.anchor.lower(): return Path(_path.relpath(self._s, o._s))
        raise ValueError(f"{self._s!r} is not in the subpath of {o._s!r}")
    def _below(self, o: Path) -> Path?:
        a, b = self._parts(), o._parts()
        if len(b) > len(a): return None
        for i in range(len(b)):
            if a[i] != b[i] and not (_WIN and a[i].lower() == b[i].lower()): return None
        return Path(_SEP.join(a[len(b):]))
    def with_name(self, name: str) -> Path:
        if not self.name: raise ValueError(f"{self!r} has an empty name")
        if not name or name == "." or _SEP in name or "/" in name: raise ValueError(f"Invalid name {name!r}")
        p = self.parent
        return Path(name) if p._s == "." else p / name
    def with_stem(self, stem: str) -> Path: return self.with_name(stem + self.suffix)
    def with_suffix(self, suffix: str) -> Path:
        if suffix and (suffix[0] != "." or suffix == "." or _SEP in suffix): raise ValueError(f"Invalid suffix {suffix!r}")
        if not self.name: raise ValueError(f"{self!r} has an empty name")
        return self.with_name(self.stem + suffix)
    # Does the end of the path fit the pattern, or with an absolute pattern the whole path?
    def match(self, path_pattern: str, case_sensitive: bool? = None) -> bool:
        p = Path(path_pattern)
        a, b = self._parts(), p._parts()
        if not b: raise ValueError("empty pattern")
        if len(b) > len(a) or p.anchor and len(b) != len(a): return False
        exact = case_sensitive ?? (not _WIN)
        for i in range(1, len(b) + 1):
            if not _fits(a[-i], b[-i], exact): return False
        return True
    # Does the pattern, in which ** stands for any number of folders, fit the whole path?
    def full_match(self, pattern: str, case_sensitive: bool? = None) -> bool: return _match_parts(self._parts(), 0, Path(pattern)._parts(), 0, case_sensitive ?? (not _WIN))

    # ------------------------------------------------------------ files and folders

    def exists(self, *, follow_symlinks: bool = True) -> bool: return cys_exists(self._s) if follow_symlinks else _path.lexists(self._s)
    def is_file(self, *, follow_symlinks: bool = True) -> bool: return cys_isfile(self._s) and (follow_symlinks or not self.is_symlink())
    def is_dir(self, *, follow_symlinks: bool = True) -> bool: return cys_isdir(self._s) and (follow_symlinks or not self.is_symlink())
    def is_symlink(self) -> bool: return _path.islink(self._s)
    def is_junction(self) -> bool: return _path.isjunction(self._s)
    def is_mount(self) -> bool: return _path.ismount(self._s)
    def _kind(self) -> int:
        v = _path._look(self._s, True)
        return v[0] & 0o170000 if v else 0
    def is_block_device(self) -> bool: return self._kind() == 0o060000
    def is_char_device(self) -> bool: return self._kind() == 0o020000
    def is_fifo(self) -> bool: return self._kind() == 0o010000
    def is_socket(self) -> bool: return self._kind() == 0o140000
    def stat(self, *, follow_symlinks: bool = True) -> _os.stat_result: return _os.stat(self._s, follow_symlinks=follow_symlinks)
    def lstat(self) -> _os.stat_result: return _os.lstat(self._s)
    def chmod(self, mode: int): _os.chmod(self._s, mode)
    # Where a link leads to
    def readlink(self) -> Path: return Path(_os.readlink(self._s))
    # Makes this path a link to `target`, or another name of the file `target`
    def symlink_to(self, target, target_is_directory: bool = False): _os.symlink(_text(target), self._s, target_is_directory)
    def hardlink_to(self, target): _os.link(_text(target), self._s)
    def samefile(self, other_path) -> bool: return _path.samefile(self._s, _text(other_path))
    def absolute(self) -> Path: return Path(_path.join(_os.getcwd(), self._s))
    # Absolute, without ".." and links
    def resolve(self, strict: bool = False) -> Path: return Path(_path.realpath(self._s, strict=strict))
    def expanduser(self) -> Path: return Path(_path.expanduser(self._s))
    # The entries of a folder, in the order of the system
    def iterdir(self) -> Iterator[Path]:
        for n in cys_listdir(self._s): yield self / n
    def glob(self, pattern: str, case_sensitive: bool? = None) -> Iterator[Path]:
        parts = Path(pattern)._parts()
        if not parts: raise ValueError("Unacceptable pattern: " + repr(pattern))
        if Path(pattern).anchor: raise NotImplementedError("Non-relative patterns are unsupported")
        only_folders = pattern.endswith("/") or pattern.endswith(_SEP)
        seen: set[str] = set()
        for s in _found(self._s, parts, 0, case_sensitive ?? (not _WIN)):
            if s not in seen and (not only_folders or cys_isdir(s)):
                seen.add(s)
                yield Path(s)
    def rglob(self, pattern: str, case_sensitive: bool? = None) -> Iterator[Path]: return self.glob("**/" + pattern, case_sensitive)
    # (folder, names of the folders in it, names of the files in it) for the whole tree
    # A link to a directory counts as a file, but with follow_symlinks=True as a directory.
    def walk(self, top_down: bool = True, on_error: (fn(OSError) -> None)? = None, follow_symlinks: bool = False) -> Iterator[(Path, list[str], list[str])]:
        dirs: list[str] = []
        files: list[str] = []
        try:
            for n in cys_listdir(self._s):
                p = self / n
                if p.is_dir() and (follow_symlinks or not p.is_symlink()): dirs.append(n)
                else: files.append(n)
        except OSError as e:
            if on_error is not None: on_error(e)
            return
        if top_down: yield (self, dirs, files)
        for d in dirs:
            for x in (self / d).walk(top_down, on_error, follow_symlinks): yield x
        if not top_down: yield (self, dirs, files)
    def mkdir(self, mode: int = 511, parents: bool = False, exist_ok: bool = False):
        if cys_exists(self._s):
            if exist_ok and cys_isdir(self._s): return
            raise FileExistsError(f"[Errno 17] File exists: {self._s!r}")
        cys_mkdir(self._s, parents)
    def rmdir(self): cys_rmdir(self._s)
    def unlink(self, missing_ok: bool = False):
        try: cys_remove(self._s)
        except FileNotFoundError as e:
            if not missing_ok: raise e
    def rename(self, target) -> Path:
        _os.rename(self._s, _text(target))
        return Path(_text(target))
    def replace(self, target) -> Path:
        _os.replace(self._s, _text(target))
        return Path(_text(target))
    def touch(self, mode: int = 438, exist_ok: bool = True):
        if exist_ok and cys_exists(self._s): _os.utime(self._s)
        else:
            with open(self._s, "a" if exist_ok else "x") as f: pass
    def open(self, mode: Literal = "r", buffering: int = -1, encoding: Literal = None, errors: Literal = None, newline: Literal = None): return open(self._s, mode, buffering, encoding, errors, newline)
    def read_text(self, encoding: str? = None, errors: str? = None, newline: str? = None) -> str:
        if encoding is None:
            with open(self._s, errors=errors, newline=newline) as f: return f.read()
        with open(self._s, "rb") as f: s = f.read().decode(encoding, errors ?? "strict")
        return _any_newlines(s) if newline is None else s
    def read_bytes(self) -> list[u8]:
        with open(self._s, "rb") as f: return f.read()
    def write_text(self, data: str, encoding: str? = None, errors: str? = None, newline: str? = None) -> int:
        if encoding is None:
            with open(self._s, "w", errors=errors, newline=newline) as f: return f.write(data)
        end = newline ?? _os.linesep
        s = data if end == "" else data.replace("\n", end)
        return self._write(s.encode(encoding, errors ?? "strict"), len(data))
    def write_bytes(self, data: list[u8]) -> int: return self._write(data, len(data))
    def _write(self, data: list[u8], n: int) -> int:
        with open(self._s, "wb") as f: f.write_bytes(data)
        return n
type PurePath = Path
type PosixPath = Path
type WindowsPath = Path
type PurePosixPath = Path
type PureWindowsPath = Path

def _fits(name: str, pattern: str, exact: bool) -> bool: return _glob.fnmatchcase(name, pattern) if exact else _glob.fnmatchcase(name.lower(), pattern.lower())
def _match_parts(a: list[str], i: int, b: list[str], k: int, exact: bool) -> bool:
    if k == len(b): return i == len(a)
    if b[k] == "**": return any(_match_parts(a, j, b, k + 1, exact) for j in range(i, len(a) + 1))
    return i < len(a) and _fits(a[i], b[k], exact) and _match_parts(a, i + 1, b, k + 1, exact)
# The paths below `base` that fit parts[k:]
def _found(base: str, parts: list[str], k: int, exact: bool) -> Iterator[str]:
    p = parts[k]
    last = k == len(parts) - 1
    if p == "**":
        if last:
            yield base
            for s in _folders(base): yield s
        else:
            for s in _found(base, parts, k + 1, exact): yield s
            for d in _folders(base):
                for s in _found(d, parts, k + 1, exact): yield s
        return
    if not _glob.has_magic(p) and (exact or not last):
        s = p if base == "." else _path.join(base, p)
        if last:
            if _path.lexists(s): yield s
        elif cys_isdir(s):
            for x in _found(s, parts, k + 1, exact): yield x
        return
    names: list[str] = []
    try: names = cys_listdir(base)
    except OSError: pass
    for n in names:
        if not _fits(n, p, exact): continue
        s = n if base == "." else _path.join(base, n)
        if last: yield s
        elif cys_isdir(s):
            for x in _found(s, parts, k + 1, exact): yield x
def _folders(base: str) -> Iterator[str]:
    names: list[str] = []
    try: names = cys_listdir(base)
    except OSError: pass
    for n in names:
        s = n if base == "." else _path.join(base, n)
        if cys_isdir(s) and not _path.islink(s):
            yield s
            for x in _folders(s): yield x
