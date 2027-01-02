# Helpers for the 'with' statement.
#
#   @contextmanager
#   def tag(name):
#       print(f"<{name}>")
#       yield name.upper()
#       print(f"</{name}>")
#   with tag("h1") as t: print(t)
#
#   with suppress(ValueError, KeyError): ...       drops these exceptions
#   with closing(thing) as t: ...                  calls thing.close() at the end

class _Managed[T]:
    _gen: Iterator[T]
    def __enter__(self) -> T: return next(self._gen)
    def __exit__(self, kind, e, trace) -> bool:
        if e is None:
            if next(self._gen, None) is not None: raise RuntimeError("generator didn't stop")
            return False
        else:
            # the exception is raised at the 'yield'; it is over when the function ends without one
            try:
                if __iter_throw(self._gen, e) is not None: raise RuntimeError("generator didn't stop after throw()")
            except StopIteration: pass
            return True

def contextmanager(f):
    def make(*args, **kwargs): return _Managed(f(*args, **kwargs))
    return make

# 'with suppress(A, B): body' is translated to 'try: body' with 'except (A, B): pass'
class suppress:
    def __enter__(self): return self
    def __exit__(self): pass

class closing[T]:
    thing: T
    def __enter__(self) -> T: return self.thing
    def __exit__(self): self.thing.close()

class nullcontext[T]:
    enter_result: T
    def __enter__(self) -> T: return self.enter_result
    def __exit__(self): pass

extern def cys_capture_begin()
extern def cys_capture_end() -> str
extern def cys_cwd() -> str threadsafe
extern def cys_chdir(path: str) threadsafe
# What is printed inside of the block goes to a file or io.StringIO(), when the block ends.
class redirect_stdout[F]:
    _to: F
    def __enter__(self) -> F:
        cys_capture_begin()
        return self._to
    def __exit__(self): self._to.write(cys_capture_end())
# The current directory inside of the block
class chdir:
    path: str
    _old: list[str] = []
    def __enter__(self):
        self._old.append(cys_cwd())
        cys_chdir(self.path)
    def __exit__(self): cys_chdir(self._old.pop())
# Base classes that say what a class is for
class AbstractContextManager:
    def __enter__(self): return self
    def __exit__(self): pass
# Several things that have to be closed: enter_context(cm), callback(f, args) and push(f); they run in reverse order at the end.
class ExitStack:
    _todo: list[fn() -> None] = []
    def callback(self, func, *args, **kwds):
        def call(): func(*args, **kwds)
        self._todo.append(call)
        return func
    def enter_context(self, cm):
        r = cm.__enter__()
        self._todo.append(lambda: cm.__exit__())
        return r
    def close(self):
        while self._todo:
            f = self._todo.pop()
            f()
    def pop_all(self) -> ExitStack:
        new = ExitStack()
        new._todo, self._todo = self._todo, new._todo
        return new
    def __enter__(self) -> ExitStack: return self
    def __exit__(self): self.close()
