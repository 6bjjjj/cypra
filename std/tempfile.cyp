# Temporary files and directories, like Python's tempfile.
#
#     with tempfile.TemporaryDirectory() as d:              # d is the path; everything is deleted at the end
#         open(os.path.join(d, "x.txt"), "w").write("hi")
#     with tempfile.NamedTemporaryFile("w+", suffix=".txt") as f:
#         f.write("hi")                                     # f.name is the path, f.file the open file; without a mode it takes bytes
#     fd, path = tempfile.mkstemp()                         # a new empty file; os.close(fd) is allowed
#
# Differences from Python: mkstemp() gives -1 in place of an open file descriptor. Nothing is deleted when the program is killed.
# There is no SpooledTemporaryFile.

import shutil, os as _os
import os.path as path

extern def cys_tempdir() -> str threadsafe
extern def cys_random_u64() -> int threadsafe
extern def cys_exists(path: str) -> bool threadsafe
extern def cys_remove(path: str) threadsafe

def gettempdir() -> str: return cys_tempdir()

# A name that nobody can guess and that is not in use.
def _name(suffix: str, prefix: str, dir: str?) -> str:
    alphabet = "abcdefghijklmnopqrstuvwxyz0123456789_"
    while True:
        v = cys_random_u64() & 0x7FFFFFFFFFFFFFFF
        s = ""
        for _ in range(10):
            s += alphabet[v % 37]
            v //= 37
        p = path.join(dir ?? cys_tempdir(), prefix + s + suffix)
        if not cys_exists(p): return p

def mkdtemp(suffix: str = "", prefix: str = "tmp", dir: str? = None) -> str:
    p = path.abspath(_name(suffix, prefix, dir))
    _os.mkdir(p, 0o700)              # nobody else may look into it
    return p
# (-1, path) of a new empty file. Python gives an open file descriptor in place of -1; os.close(-1) does nothing.
def mkstemp(suffix: str = "", prefix: str = "tmp", dir: str? = None, text: bool = False) -> (int, str):
    p = path.abspath(_name(suffix, prefix, dir))
    open(p, "x").close()
    _os.chmod(p, 0o600)
    return (-1, p)
def gettempprefix() -> str: return "tmp"

class TemporaryDirectory:
    name: str
    def __init__(self, suffix: str = "", prefix: str = "tmp", dir: str? = None): self.name = mkdtemp(suffix, prefix, dir)
    def __enter__(self) -> str: return self.name
    def __exit__(self): self.cleanup()
    def cleanup(self): shutil.rmtree(self.name, ignore_errors=True)

# A file with a name that is deleted when it is closed. The mode has to be written in the call: with "b" the contents are bytes.
def NamedTemporaryFile(mode: Literal = "w+b", buffering: int = -1, encoding: Literal = None, newline: Literal = None, suffix: str = "", prefix: str = "tmp", dir: str? = None, delete: bool = True, errors: Literal = None):
    p = mkstemp(suffix, prefix, dir)[1]
    return _Temporary(open(p, mode, buffering, encoding, errors, newline), p, delete)
def TemporaryFile(mode: Literal = "w+b", buffering: int = -1, encoding: Literal = None, newline: Literal = None, suffix: str = "", prefix: str = "tmp", dir: str? = None, errors: Literal = None):
    return NamedTemporaryFile(mode, buffering, encoding, newline, suffix, prefix, dir, True, errors)
class _Temporary[F]:
    file: F
    name: str
    delete: bool
    _done: bool = False
    def __enter__(self) -> _Temporary[F]: return self
    def __exit__(self): self.close()
    def write(self, data) -> int: return self.file.write(data)
    def writelines(self, lines):
        for x in lines: self.file.write(x)
    def read(self, n: int = -1): return self.file.read(n)
    def readline(self): return self.file.readline()
    def readlines(self): return self.file.readlines()
    def seek(self, offset: int, whence: int = 0) -> int: return self.file.seek(offset, whence)
    def tell(self) -> int: return self.file.tell()
    def truncate(self, size: int? = None) -> int: return self.file.truncate(size)
    def flush(self): self.file.flush()
    @property
    def closed(self) -> bool: return self._done
    def __iter__(self): return iter(self.file.readlines())
    # Everything written so far, as text
    def read_back(self) -> str:
        self.file.flush()
        with open(self.name) as f: return f.read()
    # Closes the file and, unless delete=False, deletes it.
    def close(self):
        if self._done: return
        self._done = True
        self.file.close()
        if self.delete and cys_exists(self.name): cys_remove(self.name)
