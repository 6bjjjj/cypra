# Functions that run when the program ends, like Python's atexit.
#
#     import atexit
#     atexit.register(print, "goodbye")
#     @atexit.register
#     def save(): ...
#
# They run in reverse order: at the normal end, after exit() and after an exception that nobody caught, but not when the program is
# killed. unregister() does not exist, because functions cannot be compared.

extern def cys_at_exit(f: fn() -> None) at_exit

_functions: list[fn() -> None] = []
def _run():
    while _functions:
        f = _functions.pop()
        try: f()
        except BaseException as e: eprint(f"Exception ignored in atexit callback: {type(e)}: {e}")
_hook: list[fn() -> None] = []
def register(func, *args, **kwargs):
    if not _hook:
        _hook.append(_run)
        cys_at_exit(_hook[0])
    def call(): func(*args, **kwargs)
    _functions.append(call)
    return func
def _clear(): _functions.clear()
