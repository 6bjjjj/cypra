# Copies of values, like Python's copy.
#
#     from copy import copy, deepcopy
#     b = copy(a)                 # a new list, dict, set or object with the same elements or fields
#     c = deepcopy(a)             # and new copies of everything inside of it
#
# An object may define __copy__ and __deepcopy__(memo). Inside of one deepcopy() objects that are shared, or that contain each other,
# are so in the copy, too; strings and numbers cannot change and are not copied. Files, sockets and functions that capture variables
# cannot be copied. Structs are values: assigning one copies it already.

class Error(Exception): pass

def copy(x):
    if hasattr(x, "__copy__"): return x.__copy__()              # first, because a json.Value is a list, a dict or a number only while the program runs
    elif isinstance(x, (int, float, f32, bool, str, i8, i16, i32, u8, u16, u32, u64, tuple)): return x
    elif isinstance(x, (list, dict, set)): return x.copy()
    else: return __clone(x)
def deepcopy(x, memo=None):
    if hasattr(x, "__deepcopy__"): return x.__deepcopy__({"": ""})
    elif isinstance(x, (int, float, f32, bool, str, i8, i16, i32, u8, u16, u32, u64)): return x
    elif isinstance(x, (list[int], list[float], list[str], list[bool], list[u8], list[f32], set[int], set[str], dict[str, str], dict[str, int], dict[int, int], dict[int, str], dict[str, float])): return x.copy()
    elif __own_copies(): return __deep_copy(x)
    else: return _through(x)
# What is sent through a channel arrives as a copy with everything that it leads to.
def _through[T](x: T) -> T:
    c = Channel[T](1)
    c.send(x)
    return c.recv()!
def replace(obj, **changes): return __replace(obj, **changes)
