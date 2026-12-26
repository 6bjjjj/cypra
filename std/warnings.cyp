# Messages about things that are not errors, like Python's warnings. They go to stderr.
#
#     import warnings
#     warnings.warn("f() is old, use g()", DeprecationWarning)
#     warnings.filterwarnings("ignore")                       # or "error": they become exceptions
#     with warnings.catch_warnings(record=True) as caught: ...
#
# Python shows "file:line: UserWarning: text" with the line of the call; here the line of the program is not known, so the message is
# "UserWarning: text". A text is shown once for every category, and DeprecationWarning only after simplefilter("default") or
# "always", as in Python outside of the main module. filterwarnings() looks at the action, a part of the message and the category.

struct WarningMessage:
    message: str
    category: str               # the name
_filters: list[(str, str, str)] = []            # action, start of the message, category
_seen: set[str] = set()
_caught: list[list[WarningMessage]] = []
_defaults = ["DeprecationWarning", "PendingDeprecationWarning", "ImportWarning", "ResourceWarning"]

def warn(message, category=UserWarning, stacklevel: int = 1, source=None):
    if _show(str(message), _name(category)): raise category(str(message))
def warn_explicit(message, category, filename: str, lineno: int): warn(message, category)
def _name(category) -> str: return type(category("")).__name__
# Prints the message unless a filter hides it; True: it has to become an exception
def _show(text: str, category: str) -> bool:
    action = "ignore" if category in _defaults else "default"
    for a, start, c in _filters[::-1]:
        if text.lower().startswith(start.lower()) and (c == "Warning" or c == category):
            action = a
            break
    if action == "ignore": return False
    if action == "error": return True
    key = category + "\0" + text
    if action != "always" and not _caught:
        if key in _seen: return False
        _seen.add(key)
    if _caught: _caught[-1].append(WarningMessage(text, category))
    else: eprint(f"{category}: {text}")
    return False
def simplefilter(action: str, category=Warning, lineno: int = 0, append: bool = False): filterwarnings(action, "", category)
def filterwarnings(action: str, message: str = "", category=Warning, module: str = "", lineno: int = 0, append: bool = False):
    if action not in ["error", "ignore", "always", "default", "module", "once"]: raise ValueError(f"invalid action: {action!r}")
    _filters.append((action, message, _name(category)))
def resetwarnings(): _filters.clear()
# Inside of the block the filters may be changed; with record=True the warnings are collected in a list.
class catch_warnings:
    record: bool = False
    _old: list[(str, str, str)] = []
    def __init__(self, record: bool = False, action: str? = None):
        self.record = record
        self._old = _filters.copy()
        if action is not None: simplefilter(action)
    def __enter__(self) -> list[WarningMessage]:
        out: list[WarningMessage] = []
        if self.record: _caught.append(out)
        return out
    def __exit__(self):
        if self.record: _caught.pop()
        _filters.clear()
        _filters.extend(self._old)
