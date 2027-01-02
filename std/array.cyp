# Lists of numbers of one C type, like Python's array.
#
#     from array import array
#     a = array("i", [1, 2, 3]);  a.append(4);  print(a, sum(a), a.tobytes())
#     f = array("d");  f.extend([1.5, 2])
#
# The code of the type has to be a literal text in the call. The numbers are kept as int or float, so an array takes 8 bytes for each;
# its code decides which numbers fit and what tobytes() gives. The code "u" for characters does not exist.

import struct as _struct
import bits as _bits

typecodes = "bBhHiIlLqQfd"
_LONG = _struct.calcsize("l")
def _low(c: str, size: int) -> int: return 0 if c.isupper() else -9223372036854775807 - 1 if size == 8 else -(1 << size * 8 - 1)
def _high(c: str, size: int) -> int: return 9223372036854775807 if size == 8 else (1 << size * 8 - (0 if c.isupper() else 1)) - 1

def array(typecode: Literal, initializer=None):
    if not __known(typecode): __error("write the code of array() as a literal text in the call: it decides the type of the numbers")
    elif len(typecode) != 1 or typecode not in "bBhHiIlLqQfd": __error("array() needs one of the codes b B h H i I l L q Q f d")
    elif typecode in "fd":
        a = ArrayType[float](typecode, [])
        if initializer is not None: a._start(initializer)
        return a
    else:
        a = ArrayType[int](typecode, [])
        if initializer is not None: a._start(initializer)
        return a
class ArrayType[T]:
    typecode: str
    _v: list[T]
    @property
    def itemsize(self) -> int: return _struct.calcsize("<" + self.typecode) if self.typecode not in "lL" else _LONG
    def _start(self, xs):
        if isinstance(xs, list[u8]): self.frombytes(xs)
        else: self.extend(xs)
    def _check(self, x: T) -> T:
        if isinstance(x, int):
            c, n = self.typecode, self.itemsize
            if x < _low(c, n) or x > _high(c, n):
                kind = {"b": "signed char", "B": "unsigned byte integer", "h": "signed short integer", "H": "unsigned short", "i": "signed integer", "I": "unsigned int"}.get(c, "integer")
                raise OverflowError(f"{kind} is {'greater than maximum' if x > 0 else 'less than minimum'}")
            return x
        else: return float(_bits.f32_from(_bits.f32_bits(f32(x)))) if self.typecode == "f" else x
    def append(self, x: T): self._v.append(self._check(x))
    def extend(self, iterable):
        if isinstance(iterable, ArrayType[T]): self._v.extend(iterable._v)
        else:
            for x in iterable: self._v.append(self._check(x))
    def fromlist(self, list): self.extend(list)
    def tolist(self) -> list[T]: return self._v.copy()
    def insert(self, i: int, x: T): self._v.insert(i, self._check(x))
    def pop(self, i: int = -1) -> T: return self._v.pop(i)
    def remove(self, x: T):
        if x not in self._v: raise ValueError("array.remove(x): x not in array")
        self._v.remove(x)
    def index(self, x: T) -> int:
        if x not in self._v: raise ValueError("array.index(x): x not in array")
        return self._v.index(x)
    def count(self, x: T) -> int: return self._v.count(x)
    def reverse(self): self._v.reverse()
    def tobytes(self) -> list[u8]:
        out: list[u8] = []
        n = self.itemsize
        c = self.typecode
        for x in self._v:
            v = 0
            if isinstance(x, int): v = x
            else: v = int(_bits.f32_bits(f32(x))) if c == "f" else _bits.f64_bits(x)
            for k in range(n): out.append(u8(v >> 8 * k & 255))
        return out
    def frombytes(self, buffer: list[u8]):
        n = self.itemsize
        if len(buffer) % n != 0: raise ValueError("bytes length not a multiple of item size")
        for i in range(0, len(buffer), n):
            v = 0
            for k in range(n): v = v | int(buffer[i + k]) << 8 * k if k < 7 else v | (int(buffer[i + k]) & 127) << 56 | (-9223372036854775807 - 1 if buffer[i + k] > 127 else 0)
            self._v.append(_number(self._v, v, self.typecode, n))
    def byteswap(self):
        b = self.tobytes()
        n = self.itemsize
        self._v.clear()
        self.frombytes([b[i // n * n + n - 1 - i % n] for i in range(len(b))])
    def buffer_info(self) -> (int, int): return (id(self), len(self._v))
    def tofile(self, f): f.write(self.tobytes())
    def fromfile(self, f, n: int):
        b = f.read(n * self.itemsize)
        self.frombytes(b)
        if len(b) < n * self.itemsize: raise EOFError("read() didn't return enough bytes")
    def __len__(self) -> int: return len(self._v)
    def __iter__(self) -> list[T]: return self._v
    def __contains__(self, x: T) -> bool: return x in self._v
    def __getitem__(self, i):
        if isinstance(i, slice):
            a, step, n = i._places(len(self._v))
            return ArrayType[T](self.typecode, [self._v[a + k * step] for k in range(n)])
        else: return self._v[i]
    def __setitem__(self, i: int, x: T): self._v[i] = self._check(x)
    def __delitem__(self, i: int): del self._v[i]
    def __add__(self, o: ArrayType[T]) -> ArrayType[T]: return ArrayType[T](self.typecode, self._v + o._v)
    def __mul__(self, n: int) -> ArrayType[T]: return ArrayType[T](self.typecode, self._v * n)
    def __eq__(self, o: ArrayType[T]) -> bool: return self._v == o._v
    def __lt__(self, o: ArrayType[T]) -> bool: return self._v < o._v
    def __copy__(self) -> ArrayType[T]: return ArrayType[T](self.typecode, self._v.copy())
    def __repr__(self) -> str: return f"array('{self.typecode}', {self._v})" if self._v else f"array('{self.typecode}')"
    def __str__(self) -> str: return repr(self)
def _number(like, v: int, c: str, n: int):
    if isinstance(like, list[float]): return float(_bits.f32_from(u32(v))) if c == "f" else _bits.f64_from(v)
    else: return v - (1 << n * 8) if c.islower() and n < 8 and v >= 1 << n * 8 - 1 else v
