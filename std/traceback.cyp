# Texts about exceptions, like Python's traceback.
#
#     import traceback
#     try: work()
#     except Exception: traceback.print_exc()                       # to stderr
#     except ValueError as e: log("".join(traceback.format_exception(e)))
#
# They name the place where the exception was raised. The calls that led there are shown only for an exception that ends the program, or
# with `cypra run --debug`; extract_tb(), walk_tb() and the classes for stack frames do not exist.

extern def cys_raised_type() -> str threadsafe
extern def cys_raised_text() -> str threadsafe
extern def cys_raised_loc() -> ptr threadsafe
extern def cys_loc_text(loc: ptr) -> str threadsafe

def _text(place: str, name: str, message: str) -> list[str]:
    out = ["Traceback (most recent call last):\n"]
    if place: out.append(f"  {place}\n")
    out.append(f"{name}: {message}\n" if message else name + "\n")
    return out
# The exception that is being handled, as Python would print it
def format_exc(limit: int? = None, chain: bool = True) -> str: return "".join(_text(cys_loc_text(cys_raised_loc()), cys_raised_type(), cys_raised_text())) if cys_raised_type() else "NoneType: None\n"
def print_exc(limit: int? = None, file=None, chain: bool = True): _put(format_exc(), file)
def _put(text: str, file=None):
    if file is None: eprint(text, end="")
    else: file.write(text)
# Both forms of Python: format_exception(e) and format_exception(type(e), e, tb)
def format_exception(exc, value=None, tb=None, limit: int? = None, chain: bool = True) -> list[str]:
    if value is None: return _text(cys_loc_text(exc._loc), type(exc), str(exc))
    else: return _text(cys_loc_text(value._loc), type(value), str(value))
def print_exception(exc, value=None, tb=None, limit: int? = None, file=None, chain: bool = True): _put("".join(format_exception(exc, value)), file)
def format_exception_only(exc, value=None) -> list[str]: return format_exception(exc, value)[-1:]
