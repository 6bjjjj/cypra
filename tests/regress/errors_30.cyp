# BAD MESSAGE: property setters.
# expected: property setters are not supported; hint: write a method set_x(...)
# actual:   error: 'x' is defined twice in this class; hint: Cypra has no overloading
class A:
    _x: int = 1
    @property
    def x(self) -> int: return self._x
    @x.setter
    def x(self, v: int): self._x = v
A().x = 3
