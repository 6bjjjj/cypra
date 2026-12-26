# C library functions that math leaves out or wraps in checks; private to the standard library.

extern "math.h" def ldexp(x: float, e: i32) -> float
extern "math.h" def ilogb(x: float) -> i32
extern "math.h" def erfc(x: float) -> float
extern "math.h" def log(x: float) -> float
extern "math.h" def exp(x: float) -> float
extern "math.h" def sqrt(x: float) -> float
extern "math.h" def sin(x: float) -> float
extern "math.h" def cos(x: float) -> float
extern "math.h" def acos(x: float) -> float
extern "math.h" def pow(x: float, y: float) -> float
extern "math.h" def log2(x: float) -> float
extern "math.h" def floor(x: float) -> float
