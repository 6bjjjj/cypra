# Kinds of values, and SimpleNamespace, like Python's types.
#
#     from types import SimpleNamespace
#     p = SimpleNamespace(name="Ali", age=30)
#     print(p.name, p.age + 1, p)
#
# The attributes are those of the call: they can be read, not changed or added; use a class for that. The types of functions, modules and
# methods do not exist here.

import json as _json

def SimpleNamespace(**kwargs):
    __notes("types.", kwargs)
    ns = Namespace()
    ns._fill(__pairs(kwargs))
    return ns
class Namespace:
    _d: dict[str, _json.Value] = {}
    def _fill(self, pairs):
        if isinstance(pairs, ((),)): pass
        else:
            self._d[pairs[0][0]] = _json._deep(pairs[0][1])
            self._fill(pairs[1:])
    def __getattr__(self, name: Literal):
        # the type comes from the calls of SimpleNamespace(), when they agree
        if __noted("types." + name) == "int": return self._at(name).as_int()
        elif __noted("types." + name) == "float": return self._at(name).as_float()
        elif __noted("types." + name) == "str": return self._at(name).as_str()
        elif __noted("types." + name) == "bool": return self._at(name).as_bool()
        else: return self._at(name)
    def _at(self, name: str) -> _json.Value:
        if name not in self._d: raise AttributeError(f"'types.SimpleNamespace' object has no attribute {name!r}")
        return self._d[name]
    @property
    def __dict__(self) -> dict[str, _json.Value]: return self._d
    def __eq__(self, o: Namespace) -> bool: return self._d == o._d
    def __repr__(self) -> str: return "namespace(" + ", ".join([f"{k}={v!r}" for k, v in self._d.items()]) + ")"
# For classes whose layout is fixed; dict proxies are dicts
def MappingProxyType(mapping): return mapping
NoneType = "NoneType"
