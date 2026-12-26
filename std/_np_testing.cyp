# numpy.testing: assertions about arrays.

from _np_core import *
from _np_kernel import Lt
from _np_more import isclose, array_equal

extern "math.h" def __builtin_floor(x: float) -> float
extern "math.h" def __builtin_log10(x: float) -> float

def assert_allclose(actual, desired, rtol: float = 1e-07, atol: float = 0.0, equal_nan: bool = True):
    good = asarray(isclose(actual, desired, rtol, atol, equal_nan))
    if not all(good._d): raise AssertionError(f"Not equal to tolerance rtol={rtol}, atol={atol}\n ACTUAL: {actual!r}\n DESIRED: {desired!r}")
def assert_array_almost_equal(actual, desired, decimal: int = 6): assert_allclose(actual, desired, 0.0, 1.5 * 10.0 ** float(-decimal))
def assert_almost_equal(actual, desired, decimal: int = 7): assert_allclose(actual, desired, 0.0, 1.5 * 10.0 ** float(-decimal))
def assert_array_equal(actual, desired):
    if not array_equal(actual, desired): raise AssertionError(f"Arrays are not equal\n ACTUAL: {actual!r}\n DESIRED: {desired!r}")
def assert_equal(actual, desired): assert_array_equal(actual, desired)
def assert_(val: bool, msg: str = ""):
    if not val: raise AssertionError(msg)
def assert_array_less(x, y):
    if not all(flat_copy(asarray(binary(Lt(), x, y)))): raise AssertionError(f"Arrays are not strictly ordered `x < y`\n x: {x!r}\n y: {y!r}")
def assert_approx_equal(actual: float, desired: float, significant: int = 7):
    size = max(abs(desired), abs(actual))
    if size == 0.0: return
    unit = 10.0 ** float(int(__builtin_floor(__builtin_log10(size))))
    if abs(desired / unit - actual / unit) >= 10.0 ** float(1 - significant): raise AssertionError(f"Items are not equal to {significant} significant digits:\n ACTUAL: {actual}\n DESIRED: {desired}")
def assert_string_equal(actual: str, desired: str):
    if actual != desired: raise AssertionError(f"Differences in strings:\n- {actual}\n+ {desired}")
# assert_raises("ValueError", f, x): the class is given by its name; or: with assert_raises("ValueError"): ...
def assert_raises(exception_class: str, callable=None, *args):
    if callable is None: __error("give assert_raises() a function: assert_raises(\"ValueError\", f, x)")
    else:
        try: callable(*args)
        except Exception as e:
            if type(e) == exception_class: return
            raise e
        raise AssertionError(f"{exception_class} not raised")
