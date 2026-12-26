# Functions for classes marked with @dataclass. The decorator itself and field() belong to the language.
#   replace(p, x=5)   a copy of p with some fields changed
#   asdict(p)         a dict from the names of the fields to their values, which must have one type
#   astuple(p)        the values as a tuple

def replace(obj, **changes): return __replace(obj, **changes)
def asdict(obj): return __asdict(obj)
def astuple(obj): return __astuple(obj)
def is_dataclass(obj) -> bool:
    if isinstance(obj, (int, float, str, bool, bytes, list, tuple, dict, set)) or obj is None: return False
    return True

def dataclass(c): return c
def field(default=None): return default
