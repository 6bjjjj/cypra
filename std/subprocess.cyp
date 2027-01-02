# Runs other programs, like Python's subprocess.
#
#     r = subprocess.run(["git", "status"], capture_output=True, text=True, check=True)
#     print(r.returncode, r.stdout)
#     text = subprocess.check_output(["sort"], input="b\na\n", text=True)
#     subprocess.run("dir | sort", shell=True)                                    # prints to the screen
#     p = subprocess.Popen(["ping", "localhost"], stdout=subprocess.PIPE, text=True)
#     for line in p.stdout: print(line, end="")
#     print(p.wait(timeout=10))
#
# As in Python, what is captured is bytes, and text with text=True, universal_newlines=True, encoding= or errors=. The compiler has to know
# which of the two it is, so these are written in the call: text=True, not text=flag. (run() and check_output() take text=flag, too: then
# r.stdout is a value that is bytes or text while the program runs, with .decode() and what both have in common.) What was not captured is
# None. In the exceptions e.output, e.stderr and e.cmd are such values, because one `except` catches the errors of all calls.
#
# Differences from Python: text is UTF-8 also where the system has another encoding; on Windows what is not UTF-8 becomes U+FFFD instead of
# an error. stdin=, stdout= and stderr= take PIPE, DEVNULL, STDOUT and None, no files. shell(cmd) is short for
# run(cmd, shell=True, capture_output=True, text=True).

from json import Value as _Value, of as _of

extern def cys_spawn(argv: list[str], how_in: int, how_out: int, how_err: int, cwd: str?, env: list[str]?) -> int threadsafe
extern def cys_spawn_file(h: int, which: int) -> File threadsafe
extern def cys_spawn_wait(h: int, seconds: float) -> bool threadsafe
extern def cys_spawn_talk(h: int, input: list[u8]?, seconds: float) -> bool threadsafe
extern def cys_spawn_got(h: int, err: bool) -> list[u8] threadsafe
extern def cys_spawn_code(h: int) -> int threadsafe
extern def cys_spawn_pid(h: int) -> int threadsafe
extern def cys_spawn_kill(h: int, force: bool) threadsafe
extern def cys_spawn_free(h: int) threadsafe
extern def cys_own(h: int) -> File threadsafe
extern def cys_platform() -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe
extern def cys_setenv(name: str, value: str?) threadsafe
extern def cys_environ() -> list[str] threadsafe
extern def cys_random_u64() -> int threadsafe
_WINDOWS = cys_platform() == "windows"

PIPE = -1
STDOUT = -2
DEVNULL = -3

class SubprocessError(Exception): pass
class CalledProcessError(SubprocessError):
    returncode: int
    cmd: _Value
    output: _Value
    stderr: _Value
    def __init__(self, returncode: int, cmd, output=None, stderr=None):
        self.returncode = returncode
        self.cmd = _of(cmd)
        self.output = _of(output)
        self.stderr = _of(stderr)
        self.message = f"Command '{cmd}' " + (f"died with {_signal_name(-returncode)}." if returncode < 0 else f"returned non-zero exit status {returncode}.")
    @property
    def stdout(self) -> _Value: return self.output
class TimeoutExpired(SubprocessError):
    cmd: _Value
    timeout: float
    output: _Value
    stderr: _Value
    def __init__(self, cmd, timeout, output=None, stderr=None):
        self.cmd = _of(cmd)
        self.timeout = float(timeout)
        self.output = _of(output)
        self.stderr = _of(stderr)
        self.message = f"Command '{cmd}' timed out after {timeout} seconds"
    @property
    def stdout(self) -> _Value: return self.output
def _signal_name(n: int) -> str:
    names = {1: "SIGHUP", 2: "SIGINT", 3: "SIGQUIT", 4: "SIGILL", 5: "SIGTRAP", 6: "SIGABRT", 7: "SIGBUS", 8: "SIGFPE", 9: "SIGKILL", 10: "SIGUSR1", 11: "SIGSEGV", 12: "SIGUSR2", 13: "SIGPIPE", 14: "SIGALRM", 15: "SIGTERM"}
    return f"<Signals.{names[n]}: {n}>" if n in names else f"unknown signal {n}"

# T is str or bytes
class CompletedProcess[T]:
    args: _Value
    returncode: int
    stdout: T?
    stderr: T?
    # Raises CalledProcessError when the exit code is not 0.
    def check_returncode(self):
        if self.returncode != 0: raise CalledProcessError(self.returncode, self.args, self.stdout, self.stderr)
    def __repr__(self) -> str:
        out, err = self.stdout, self.stderr
        return f"CompletedProcess(args={self.args!r}, returncode={self.returncode}" + ("" if out is None else f", stdout={out!r}") + ("" if err is None else f", stderr={err!r}") + ")"

# In which form a program wants the output: the list has no elements, only a type
struct _Form[T]:
    like: list[T]
    encoding: str           # "" for bytes
    errors: str
    text: bool = True
def _form(text: Literal, universal: Literal, encoding: Literal, errors: Literal):
    if __known(text) and __known(universal) and __known(encoding) and __known(errors):
        if text is not None and universal is not None and not text == universal: static_error("Cannot disambiguate when both text and universal_newlines are supplied but different. Pass one or the other.")
        elif text or universal or encoding or errors: return _text_form(encoding, errors)
        else: return _Form[list[u8]]([], "", "", False)
    elif __known(text) and __known(universal) and (text or universal): return _text_form(encoding, errors)
    elif isinstance(encoding, str) or isinstance(errors, str): return _text_form(encoding, errors)
    else: return _Form[_Value]([], *_names(encoding, errors), bool(text) or bool(universal) or bool(encoding) or bool(errors))
def _text_form(encoding, errors) -> _Form[str]: return _Form[str]([], *_names(encoding, errors))
def _names(encoding, errors) -> (str, str): return (encoding or "utf-8", errors or ("replace" if _WINDOWS and not encoding else "strict"))
# What a pipe gave, in that form; None when there was no pipe
def _given[T](form: _Form[T], b: list[u8]?) -> T?:
    if b is None: return None
    elif isinstance(form.like, list[str]): return _text(b, form.encoding, form.errors)
    elif isinstance(form.like, list[list[u8]]): return b
    else: return _Value.Str(_text(b, form.encoding, form.errors)) if form.text else _Value.Bytes(b)
def _text(b: list[u8], encoding: str, errors: str) -> str:
    s = b.decode(encoding, errors)
    return s.replace("\r\n", "\n").replace("\r", "\n") if "\r" in s else s
# The input of a program: text is written as to a text file
def _input[T](form: _Form[T], x) -> list[u8]?:
    if x is None: return None
    elif isinstance(x, _Value): return _input(form, x.as_str()) if form.text else _input(form, x.as_bytes())
    elif isinstance(x, str):
        if isinstance(form.like, list[list[u8]]): static_error("without text=True the input is bytes: write text=True, or input=x.encode()")
        elif not form.text: raise TypeError("a bytes-like object is required, not 'str'")
        else: return (x.replace("\n", "\r\n") if _WINDOWS else x).encode(form.encoding, form.errors)
    else:
        if isinstance(form.like, list[str]): static_error("with text=True the input is a str: write input=x.decode()")
        elif form.text: raise TypeError("write() argument must be str, not bytes")
        else: return x

struct _Missing: pass
# The words of a command: a list or tuple of texts and paths; one text is a line for the shell or the name of a program
def _words(args) -> list[str]:
    if isinstance(args, str): return [args]
    elif isinstance(args, tuple): return _tuple_words(args)
    else: return [str(a) for a in args]
# r.args and e.cmd: a command line for the shell is a text, the words of a program are a list
def _shown(args, words: list[str]) -> _Value:
    if isinstance(args, str): return _Value.Str(args)
    else: return _Value.List([_Value.Str(w) for w in words])
def _tuple_words(t) -> list[str]:
    if isinstance(t, vartuple): return [str(a) for a in t]
    elif isinstance(t, ((),)): return []
    else: return [str(t[0])] + _tuple_words(t[1:])
def _how(x: int?, which: int) -> int:
    if x is None: return 0
    if x == PIPE: return 1
    if x == DEVNULL: return 2
    if x == STDOUT and which == 2: return 3
    raise ValueError(f"unknown redirection {x}")
def _env(env) -> list[str]?:
    if env is None: return None
    else: return [f"{k}={v}" for k, v in env.items()]
def _path(p) -> str?:
    if p is None: return None
    else: return str(p)

def run(args, input=None, capture_output: bool = False, check: bool = False, cwd=None, env=None, text: Literal = None, shell: bool = False, timeout=None, stdin: int? = None,
        stdout: int? = None, stderr: int? = None, universal_newlines: Literal = None, encoding: Literal = None, errors: Literal = None, bufsize: int = -1):
    form = _form(text, universal_newlines, encoding, errors)
    return _run(form, args, _input(form, input), capture_output, check, cwd, env, shell, timeout, stdin, stdout, stderr)
def _run[T](form: _Form[T], args, data: list[u8]?, capture_output: bool, check: bool, cwd, env, shell: bool, timeout, stdin: int?, stdout: int?, stderr: int?) -> CompletedProcess[T]:
    words = _words(args)
    shown = _shown(args, words)
    out, err = _how(stdout, 1), _how(stderr, 2)
    if data is not None and stdin is not None: raise ValueError("stdin and input arguments may not both be used.")
    if capture_output:
        if stdout is not None or stderr is not None: raise ValueError("stdout and stderr arguments may not be used with capture_output.")
        out, err = 1, 1
    p = _start(words, shell, 1 if data is not None else _how(stdin, 0), out, err, _path(cwd), _env(env))
    got = lambda which: cys_spawn_got(p._h, which == 1) if (err if which == 1 else out) == 1 else None
    ended = False
    try: ended = cys_spawn_talk(p._h, data, -1.0 if timeout is None else float(timeout))
    except KeyboardInterrupt:
        p.kill()
        cys_spawn_talk(p._h, None, -1.0)
        raise
    if not ended:
        p.kill()
        cys_spawn_talk(p._h, None, -1.0)
        # as in Python: on Windows in the form that was asked for, elsewhere bytes, or None when nothing had come
        if _WINDOWS: raise TimeoutExpired(shown, timeout ?? 0, _given(form, got(0)), _given(form, got(1)))
        raise TimeoutExpired(shown, timeout ?? 0, got(0) or None, got(1) or None)
    r = CompletedProcess[T](shown, cys_spawn_code(p._h), _given(form, got(0)), _given(form, got(1)))
    cys_spawn_free(p._h)
    if check: r.check_returncode()
    return r
struct _Started:
    _h: int
    def kill(self): cys_spawn_kill(self._h, True)
def _start(words: list[str], shell: bool, a: int, b: int, c: int, cwd: str?, env: list[str]?) -> _Started:
    if not shell: return _Started(cys_spawn(words, a, b, c, cwd, env))
    if cys_platform() != "windows": return _Started(cys_spawn(["/bin/sh", "-c"] + words, a, b, c, cwd, env))
    # cmd.exe cannot read arguments with the usual quoting, but it reads a variable's value as if it had been typed.
    name = f"CYPRA_SHELL_{cys_random_u64() & 0xFFFFFFFFFFFF}"
    line = _expand(" ".join(words))
    if env is not None: return _Started(cys_spawn(["cmd.exe", "/d", "/c", f"%{name}%"], a, b, c, cwd, env + [f"{name}={line}"]))
    cys_setenv(name, line)
    try: return _Started(cys_spawn(["cmd.exe", "/d", "/c", f"%{name}%"], a, b, c, cwd, None))
    finally: cys_setenv(name, None)
# %NAME% by hand, because the value of a variable is not expanded again.
def _expand(cmd: str) -> str:
    parts = cmd.split("%")
    out = parts[0]
    i = 1
    while i < len(parts):
        v = cys_getenv(parts[i]) if i + 1 < len(parts) and parts[i] else None
        if v is not None:
            out += v + parts[i + 1]
            i += 2
        else:
            out += "%" + parts[i]
            i += 1
    return out

# Runs a command line through the system's shell (cmd.exe or /bin/sh): pipes, redirections and wildcards work.
# Never build `cmd` from untrusted text.
def shell(cmd: str, input: str? = None, capture_output: bool = True, check: bool = False, cwd: str? = None) -> CompletedProcess[str]:
    return run(cmd, input, capture_output, check, cwd, None, True, True)

def call(args, input=None, cwd=None, env=None, shell: bool = False, timeout=None, stdin: int? = None, stdout: int? = None, stderr: int? = None) -> int:
    return run(args, input, False, False, cwd, env, None, shell, timeout, stdin, stdout, stderr).returncode
def check_call(args, input=None, cwd=None, env=None, shell: bool = False, timeout=None, stdin: int? = None, stdout: int? = None, stderr: int? = None) -> int:
    return run(args, input, False, True, cwd, env, None, shell, timeout, stdin, stdout, stderr).returncode
def check_output(args, input=None, cwd=None, env=None, text: Literal = None, shell: bool = False, timeout=None, stdin: int? = None, stderr: int? = None, universal_newlines: Literal = None, encoding: Literal = None, errors: Literal = None):
    return run(args, input, False, True, cwd, env, text, shell, timeout, stdin, PIPE, stderr, universal_newlines, encoding, errors).stdout!
# (exit code, output) of a shell command; the final newline is removed.
def getstatusoutput(cmd: str, encoding: str? = None, errors: str? = None) -> (int, str):
    r = _run(_text_form(encoding, errors), cmd, None, False, False, None, None, True, None, None, PIPE, STDOUT)
    return (r.returncode, r.stdout!.removesuffix("\n"))
def getoutput(cmd: str, encoding: str? = None, errors: str? = None) -> str: return getstatusoutput(cmd, encoding, errors)[1]

# A program that runs while this one goes on
def Popen(args, bufsize: int = -1, executable: str? = None, stdin: int? = None, stdout: int? = None, stderr: int? = None, shell: bool = False, cwd=None, env=None, universal_newlines: Literal = None,
          text: Literal = None, encoding: Literal = None, errors: Literal = None, creationflags: int = 0, start_new_session: bool = False):
    form = _form(text, universal_newlines, encoding, errors)
    how = [_how(stdin, 0), _how(stdout, 1), _how(stderr, 2)]
    words = _words(args)
    shown = _shown(args, words)
    p = _start(words, shell, how[0], how[1], how[2], _path(cwd), _env(env))
    piped = [h == 1 for h in how]
    if isinstance(form.like, list[str]):
        if form.encoding.lower().replace("_", "-") not in ["utf-8", "utf8"]: raise LookupError(f"the pipes of a Popen are read as UTF-8, not as {form.encoding!r}: take bytes, and .decode({form.encoding!r})")
        return Process[File, str](shown, p._h, form, piped, [None, None, None], lambda f: f, cys_own(p._h))
    elif isinstance(form.like, list[list[u8]]): return Process[BinaryFile, list[u8]](shown, p._h, form, piped, [None, None, None], lambda f: BinaryFile(f), cys_own(p._h))
    else: static_error("Popen() has to know while compiling whether its pipes give text or bytes: write text=True, or leave it out")
class Process[F, T]:
    args: _Value
    _h: int
    _form: _Form[T]
    _piped: list[bool]
    _files: list[F?]
    _open: fn(File) -> F
    _own: File                      # gives the process back when the last object with it is gone; the program goes on
    returncode: int? = None
    def _pipe(self, i: int) -> F?:
        if not self._piped[i]: return None
        f = self._files[i]
        if f is not None: return f
        make = self._open
        g = make(cys_spawn_file(self._h, i))
        self._files[i] = g
        return g
    # The ends of the pipes, as open files; None for a stream that is no pipe
    @property
    def stdin(self) -> F?: return self._pipe(0)
    @property
    def stdout(self) -> F?: return self._pipe(1)
    @property
    def stderr(self) -> F?: return self._pipe(2)
    @property
    def pid(self) -> int: return cys_spawn_pid(self._h)
    # The exit code when the program has ended, else None
    def poll(self) -> int?:
        if self.returncode is None and cys_spawn_wait(self._h, 0.0): self.returncode = cys_spawn_code(self._h)
        return self.returncode
    def wait(self, timeout=None) -> int:
        if not cys_spawn_wait(self._h, -1.0 if timeout is None else float(timeout)): raise TimeoutExpired(self.args, timeout ?? 0)
        code = cys_spawn_code(self._h)
        self.returncode = code
        return code
    # Sends the input, waits for the end and gives what the program wrote: (stdout, stderr)
    def communicate(self, input=None, timeout=None) -> (T?, T?):
        data = _input(self._form, input)
        done: list[list[u8]] = [[], []]
        w = self._files[0]
        if w is not None:
            if data is not None: _send(w, data)
            w.close()
            data = None
        for i in [1, 2]:
            f = self._files[i]
            if f is not None: done[i - 1] = f.read_bytes()
        if not cys_spawn_talk(self._h, data, -1.0 if timeout is None else float(timeout)): raise TimeoutExpired(self.args, timeout ?? 0)
        self.returncode = cys_spawn_code(self._h)
        rest = [done[i] + cys_spawn_got(self._h, i == 1) if self._piped[i + 1] else None for i in [0, 1]]
        return (_given(self._form, rest[0]), _given(self._form, rest[1]))
    def kill(self): cys_spawn_kill(self._h, True)
    def terminate(self): cys_spawn_kill(self._h, False)
    def send_signal(self, sig: int): cys_spawn_kill(self._h, sig == 9)
    def __enter__(self) -> Process[F, T]: return self
    def __exit__(self):
        for f in self._files:
            if f is not None: f.close()
        self.wait()
    def __repr__(self) -> str: return f"<Popen: returncode: {self.returncode} args: {self.args!r}>"
def _send(f, data: list[u8]):
    if isinstance(f, BinaryFile): f.write(data)
    else: f.write_bytes(data)
def list2cmdline(seq: list[str]) -> str: return " ".join([f"\"{s}\"" if " " in s or "\t" in s or not s else s for s in seq])
