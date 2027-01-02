# The Cypra standard library

This is the reference of all modules that come with Cypra. Modules and functions have the same names as in Python wherever the meaning is the same, so
many sections end with a paragraph "Differences from Python". If the language is new to you, begin with the [tutorial](TUTORIAL.md).

A module is used in one of two ways:

```python
import math
from random import randint
print(math.sqrt(16), 1 <= randint(1, 6) <= 6)
```
```text
4.0 True
```

Every example here is a complete program, and the text after it is what it really prints (`python tests/docs.py` checks this). The source of each module is written in Cypra (only a few inner loops and the ways to the system are C), in the folder `std/`,
and every file begins with a short description.

| Topic | Modules |
|---|---|
| Arrays | [numpy](#numpy) · [numpy.linalg](#numpylinalg) · [numpy.random](#numpyrandom) · [numpy.fft](#numpyfft) · [numpy.testing](#numpytesting) · [numpy.exceptions](#numpyexceptions) |
| Numbers | [math](#math) · [cmath](#cmath) · [random](#random) · [statistics](#statistics) · [decimal](#decimal) · [fractions](#fractions) · [bigint](#bigint) · [colorsys](#colorsys) |
| Containers and functions | [collections](#collections) · [dataclasses](#dataclasses) · [itertools](#itertools) · [functools](#functools) · [operator](#operator) · [contextlib](#contextlib) · [heapq](#heapq) · [bisect](#bisect) · [array](#array) · [copy](#copy) · [types](#types) |
| Text | [string](#string) · [textwrap](#textwrap) · [re](#re) · [difflib](#difflib) · [pprint](#pprint) · [html](#html) · [shlex](#shlex) · [keyword](#keyword) |
| Data formats | [json](#json) · [csv](#csv) · [base64](#base64) · [binascii](#binascii) · [struct](#struct) · [zlib](#zlib) · [gzip](#gzip) · [zipfile](#zipfile) · [configparser](#configparser) · [mimetypes](#mimetypes) · [wave](#wave) |
| Security | [hashlib](#hashlib) · [hmac](#hmac) · [secrets](#secrets) · [uuid](#uuid) · [getpass](#getpass) |
| Time | [datetime](#datetime) · [time](#time) · [calendar](#calendar) · [timeit](#timeit) |
| System and files | [os](#os) · [os.path](#ospath) · [pathlib](#pathlib) · [io](#io) · [sys](#sys) · [glob](#glob) · [shutil](#shutil) · [tempfile](#tempfile) · [subprocess](#subprocess) · [signal](#signal) · [platform](#platform) · [errno](#errno) · [atexit](#atexit) · [gc](#gc) |
| Several things at once | [threading](#threading) · [queue](#queue) · [concurrent.futures](#concurrentfutures) · [asyncio](#asyncio) |
| Command line programs and messages | [argparse](#argparse) · [logging](#logging) · [warnings](#warnings) · [traceback](#traceback) · [doctest](#doctest) |
| Web sites | [web](#web) · [web.app](#webapp) · [web.ui](#webui) · [web.forms](#webforms) · [web.data](#webdata) · [web.charts](#webcharts) · [web.motion](#webmotion) · [web.theme](#webtheme) · [web.icons](#webicons) · [web.core](#webcore) · [web.secure](#websecure) · [web.spring](#webspring) |
| Network | [net](#net) · [http](#http) · [requests](#requests) · [requests.exceptions](#requestsexceptions) · [socket](#socket) · [urllib.parse](#urllibparse) · [urllib.request](#urllibrequest) · [urllib.error](#urlliberror) |
| Games and pictures | [pygame](#pygame) · [pygame.color](#pygamecolor) · [pygame.constants](#pygameconstants) · [pygame.display](#pygamedisplay) · [pygame.draw](#pygamedraw) · [pygame.event](#pygameevent) · [pygame.font](#pygamefont) · [pygame.image](#pygameimage) · [pygame.joystick](#pygamejoystick) · [pygame.key](#pygamekey) · [pygame.locals](#pygamelocals) · [pygame.mask](#pygamemask) · [pygame.math](#pygamemath) · [pygame.mixer](#pygamemixer) · [pygame.mouse](#pygamemouse) · [pygame.rect](#pygamerect) · [pygame.sprite](#pygamesprite) · [pygame.surface](#pygamesurface) · [pygame.time](#pygametime) · [pygame.transform](#pygametransform) · [moderngl](#moderngl) · [gl2d](#gl2d) · [glm](#glm) · [noise](#noise) · [synth](#synth) · [quality](#quality) · [PIL](#pil) · [PIL.Image](#pilimage) |
| Fast loops | [gpu](#gpu) · [simd](#simd) · [bits](#bits) · [hints](#hints) |
| Language models | [llm](#llm) · [llm.gguf](#llmgguf) · [llm.kernels](#llmkernels) · [llm.model](#llmmodel) · [llm.tokenizer](#llmtokenizer) |

**How to read the tables:** `x: int = 5` is a parameter with a default value, and `-> int?` means that the result is a number or `None`. A name that begins with a dot, such as `.append(x)`,
is a method (or a property) of the class named above it.

## Names that need no import

These work in every program. The details are in [section 13 of the specification](SPEC.md#13-built-ins).

| Name | What it does |
|---|---|
| `print(...)`, `eprint(...)`, `input(prompt)` | print, print to the standard error output, read a line |
| `len`, `range`, `enumerate`, `zip`, `reversed`, `sorted` | the length, going through the elements, sorting |
| `map(f, xs)`, `filter(f, xs)`, `any`, `all`, `sum`, `min`, `max` | operations on all elements |
| `abs`, `round`, `divmod`, `pow` | arithmetic |
| `int`, `float`, `str`, `bool`, `list`, `dict`, `set`, `tuple`, `bytes` | conversion between types |
| `ord`, `chr`, `hex`, `bin`, `oct`, `repr`, `type`, `isinstance`, `hash`, `id` | information about values, and values as text |
| `getattr(x, "name")`, `setattr`, `hasattr`, `issubclass` | fields of an object by a name that is known at compile time, and how classes are related |
| `iter`, `next` | generators |
| `open(path, mode)` | open a file. On Windows a text file is written with `\r\n` at the ends of lines, as Python does |
| `exit(code)` | ends the program after the `finally` blocks; the same as `raise SystemExit(code)` |
| `Channel[T](n)`, `spawn f(x)`, `parallel for` | work on several cores |

The built-in exceptions: `ValueError`, `IndexError`, `KeyError`, `TypeError`, `ZeroDivisionError`, `OverflowError` (the number does not fit in 64 bits), `NoneError` (the value is `None` where that is not
allowed), `RuntimeError`, `NotImplementedError`, `NameError`, `AttributeError`, `OSError`, `FileNotFoundError`, `AssertionError`, `MemoryError`, `EOFError` (the input has ended), `StopIteration`. All of them derive from `Exception`.

## `math`

Mathematical functions and constants. The trigonometric functions use radians.

| Name | What it does |
|---|---|
| `pi`, `e`, `tau`, `inf`, `nan` | constants: π, the base of the natural logarithm, 2π, infinity, and "not a number" |
| `sqrt(x)`, `cbrt(x)` | the square root, and the cube root |
| `sin(x)`, `cos(x)`, `tan(x)` | the trigonometric functions |
| `asin(x)`, `acos(x)`, `atan(x)`, `atan2(y, x)` | the inverse trigonometric functions |
| `sinh(x)`, `cosh(x)`, `tanh(x)`, `asinh(x)`, `acosh(x)`, `atanh(x)` | the hyperbolic functions and their inverses |
| `exp(x)`, `expm1(x)` | e to the power x, and the same minus 1, precise for small numbers |
| `log(x, base=None)`, `log2(x)`, `log10(x)`, `log1p(x)` | the natural logarithm or the one to a given base, to base 2, to base 10, and the logarithm of 1 + x |
| `floor(x)`, `ceil(x)`, `trunc(x)` | round down, up, and towards zero; the result is an `int` |
| `fabs(x)`, `fmod(x, y)`, `copysign(x, y)` | the absolute value, the remainder with the sign of x, and the value of x with the sign of y |
| `hypot(x, y)`, `dist(a, b)` | the length of the hypotenuse, and the distance between two points given as lists |
| `degrees(x)`, `radians(x)` | from radians to degrees, and back |
| `isnan(x)`, `isinf(x)`, `isfinite(x)` | is it `nan`? is it infinite? is it an ordinary number? |
| `isclose(a, b, rel_tol=1e-9, abs_tol=0.0)` | are the two numbers very close to each other? |
| `gcd(a, b)`, `lcm(a, b)` | the greatest common divisor, and the least common multiple |
| `factorial(n)`, `comb(n, k)`, `perm(n, k)` | the factorial, combinations, and permutations |
| `isqrt(n)` | the integer square root (without a fraction) |
| `prod(xs)` | the product of the elements of a list that is not empty |
| `erf(x: float) -> float`, `erfc(x: float) -> float` | the error function, and 1 minus it |
| `exp2(x: float) -> float` | 2 to the power x |
| `nextafter(x: float, y: float) -> float` | the next float after x in the direction of y |
| `frexp(x: float) -> (float, int)` | (m, e) with x == m * 2 ** e and 0.5 <= abs(m) < 1 |
| `fsum(data) -> float` | the correctly rounded sum of floats or ints: `parts` are non-overlapping floats whose sum is exact (Shewchuk) |
| `gamma(x: float) -> float` | gamma(n + 1) == factorial(n) |
| `ldexp(x: float, e: int) -> float` | x * 2 ** e |
| `lgamma(x: float) -> float` | the logarithm of abs(gamma(x)) |
| `modf(x: float) -> (float, float)` | (fraction, integer part), both with the sign of x |
| `pow(x: float, y: float) -> float` | always a float, unlike x ** y for ints |
| `remainder(x: float, y: float) -> float` | the rest of x / y with the quotient rounded to the nearest integer |
| `sumprod(xs, ys)` | sum of x * y for the pairs of two sequences |
| `ulp(x: float) -> float` | the distance to the next larger float |

```python
import math
print(math.sqrt(16), math.hypot(3, 4), math.floor(-2.5), math.ceil(2.1), round(math.sin(math.pi / 2), 3))
print(math.gcd(12, 18), math.factorial(10), math.comb(5, 2), math.isqrt(99), math.prod([2, 3, 4]))
print(math.log(8, 2), math.degrees(math.pi), math.isclose(0.1 + 0.2, 0.3), math.fsum([0.1] * 10))
```
```text
4.0 5.0 -3 3 1.0
6 3628800 10 9 24
3.0 180.0 True 1.0
```

**Differences from Python:** `factorial`, `comb`, `perm` and `prod` of integers raise `OverflowError` beyond 64 bits (`factorial(21)`, for example); the module `bigint` has versions without a limit.

## `numpy`

Arrays of numbers with any number of dimensions, with the names of numpy, its results and its way of printing. Written completely in Cypra, without Python and without any external library.

| Group | Functions |
|---|---|
| Creation | `array`, `zeros`, `ones`, `full`, `arange`, `linspace`, `eye`, `diag`, `meshgrid`, `fromfunction`, and their `_like` forms |
| Shape | `reshape`, `ravel`, `transpose` and `a.T`, `concatenate`, `stack`, `vstack`, `hstack`, `split`, `tile`, `repeat`, `flip`, `roll`, `pad` |
| Selection | `a[1:, ::2]`, `a[a > 0]`, `a[[2, 0]]`, `where`, `nonzero`, `take`, `unique`, `isin` |
| Arithmetic | the operators and `+=` with broadcasting, `exp`, `log`, `sin`, `sqrt`, `clip`, `round`, `@`, `dot`, `outer`, `kron`, `cross` |
| Statistics | `sum`, `mean`, `std`, `min`, `max`, `argmax`, `cumsum`, `median`, `percentile`, `histogram`, `cov`, `corrcoef` with `axis`, and their `nan...` forms |
| Sorting | `sort`, `argsort`, `searchsorted`, `lexsort` |
| [np.linalg](#numpylinalg) | `solve`, `inv`, `det`, `qr`, `svd`, `eigh`, `eig`, `lstsq`, `cholesky`, `norm`, `pinv`, `matrix_rank` |
| [np.random](#numpyrandom) | `default_rng(seed)`: the same seed gives the same numbers as numpy |
| [np.fft](#numpyfft) and [np.testing](#numpytesting) | `fft`, `ifft`, `rfft`, `fftfreq`..., and `assert_allclose` |
| Files | `loadtxt`, `savetxt` |
| `array2string(...)`, `array_repr(a) -> str`, `array_str(a) -> str`, `get_printoptions() -> dict[str, int]`, `set_printoptions(...)` | an array as text, and how it is printed |
| `asanyarray(a, dtype = None)`, `asarray_chkfinite(a)`, `ascontiguousarray(a, dtype = None)`, `asfortranarray(a, dtype = None)`, `astype(x, dtype)`, `copy(a, order: str = "K")` | make an array of something else, or copy it |
| `empty(shape: Items, dtype = float, order: str = "C")`, `empty_like(a, dtype = None)`, `identity(n: int, dtype = float)`, `broadcast_arrays(a, b)`, `broadcast_shapes(a, b)`, `mgrid`, `ogrid`, `r_`, `c_`, `s_`, `index_exp` | more ways to make arrays, and shapes that fit together |
| `fliplr(m)`, `flipud(m)`, `permute_dims(a, axes)`, `matrix_transpose(a)`, `trace(a, offset: int = 0)`, `take(a, indices, axis=None, out=None, mode: str = "raise")`, `shape(a)`, `size(a, axis=None) -> int`, `ndim(a) -> int`, `isscalar(x)` | the shape, and elements by their place |
| `abs`, `absolute`, `fabs`, `positive(a)`, `negative`, `sign`, `signbit`, `copysign`, `reciprocal` | the absolute value and the sign |
| `add`, `subtract`, `multiply`, `divide`, `true_divide`, `floor_divide`, `mod`, `remainder`, `fmod`, `divmod(a, b)`, `power`, `pow`, `square`, `sqrt`, `cbrt`, `gcd`, `lcm` | the operators as functions, powers and roots |
| `exp`, `exp2`, `expm1`, `log`, `log2`, `log10`, `log1p`, `logaddexp`, `logaddexp2(a, b)` | exponential functions and logarithms |
| `sin`, `cos`, `tan`, `arcsin`, `asin`, `arccos`, `acos`, `arctan`, `atan`, `arctan2`, `atan2`, `sinh`, `cosh`, `tanh`, `arcsinh`, `asinh`, `arccosh`, `acosh`, `arctanh`, `atanh`, `hypot`, `sinc(x)`, `deg2rad(a)`, `radians(a)`, `rad2deg(a)`, `degrees(a)` | trigonometry and the hyperbolic functions |
| `round(a, decimals: int = 0, out=None)`, `around(a, decimals: int = 0, out=None)`, `rint`, `fix(a)`, `floor`, `ceil`, `trunc`, `clip(a, a_min=None, a_max=None, out=None, min=None, max=None)` | rounding and limits |
| `max(a, axis=None, out=None, keepdims = False, initial=None, where=None)`, `amax(a, axis=None, out=None, keepdims = False, initial=None, where=None)`, `maximum`, `fmax`, `min(a, axis=None, out=None, keepdims = False, initial=None, where=None)`, `amin(a, axis=None, out=None, keepdims = False, initial=None, where=None)`, `minimum`, `fmin`, `argmax(a, axis=None, out=None, keepdims = False)`, `argmin(a, axis=None, out=None, keepdims = False)`, `argpartition(a, kth, axis: int = -1)` | the greatest and the smallest elements, of one array or of two |
| `mean(a, axis=None, dtype = None, out=None, keepdims = False, where=None)`, `std(...)`, `var(...)`, `prod(a, axis=None, dtype = None, out=None, keepdims = False, initial=None, where=None)`, `cumsum(a, axis=None, dtype = None, out=None)`, `cumprod(a, axis=None, dtype = None, out=None)`, `cumulative_sum(x, axis=None)`, `cumulative_prod(x, axis=None)`, `nancumsum(a, axis=None)`, `nancumprod(a, axis=None)` | sums, products and statistics |
| `all(a, axis=None, out=None, keepdims = False, where=None)`, `any(a, axis=None, out=None, keepdims = False, where=None)`, `logical_and`, `logical_or`, `logical_not`, `logical_xor`, `equal`, `not_equal`, `less`, `less_equal`, `greater`, `greater_equal` | truth values and comparisons |
| `isfinite`, `isinf`, `isnan`, `isneginf(a)`, `isposinf(a)`, `iscomplex(a)` | questions about every element |
| `bitwise_and`, `bitwise_or`, `bitwise_xor`, `bitwise_not`, `bitwise_invert`, `invert`, `bitwise_left_shift`, `bitwise_right_shift`, `left_shift`, `right_shift` | operations on bits |
| `real(a)`, `imag(a)`, `conj(a)`, `conjugate(a)`, `angle(z, deg=False)` | the parts of complex numbers |
| `dot(a, b, out=None)`, `matmul(a, b, out=None)`, `concat(arrays: Items, axis=0)`, `polyfit(x, y, deg: int, rcond: float? = None, w=None)`, `hamming(M: int) -> ndarray[float, (int,)]`, `hanning(M: int) -> ndarray[float, (int,)]` | products, joining, a polynomial through points, and windows for signals |
| `pi`, `e`, `inf`, `nan`, `euler_gamma`, `little_endian`, `True_`, `False_` | constants |
| `bool(x=False)`, `bool_(x=False)`, `int8(x=0)`, `byte(x=0)`, `int16(x=0)`, `short(x=0)`, `int32(x=0)`, `intc(x=0)`, `int64(x=0)`, `int_(x=0)`, `intp(x=0)`, `longlong(x=0)`, `uint8(x=0)`, `ubyte(x=0)`, `uint16(x=0)`, `ushort(x=0)`, `uint32(x=0)`, `uintc(x=0)`, `uint64(x=0)`, `uint(x=0)`, `uintp(x=0)`, `float32(x=0.0)`, `single(x=0.0)`, `float64(x=0.0)`, `double(x=0.0)` | the types of elements, with their other names |
| `number`, `integer`, `signedinteger`, `unsignedinteger`, `inexact`, `floating`, `complexfloating` | kinds of types, for `issubdtype` |
| `generic` | groups of them, for issubdtype() |
| `nditer(a)` | the elements one after another |
| `partition(a, kth, axis: int = -1)` | sorted completely |
| `sum(a, axis=None, dtype = None, out=None, keepdims = False, initial=None, where=None)` | these names hide the built-in functions, so this part comes last and the module does not use them |

```python
import numpy as np
a = np.arange(12).reshape(3, 4)
print(a[a % 2 == 0], a.sum(axis=0))
print(a @ a.T)
x = np.linalg.solve(np.array([[2.0, 1.0], [1.0, 3.0]]), np.array([3.0, 5.0]))
print(x, np.random.default_rng(42).integers(0, 10, size=5))
```
```text
[ 0  2  4  6  8 10] [12 15 18 21]
[[ 14  38  62]
 [ 38 126 214]
 [ 62 214 366]]
[0.8 1.4] [0 7 6 4 4]
```

The type of an array is `np.ndarray[float, (int, int)]`: the type of the elements and the type of the shape. So the compiler knows the number of dimensions, and a function without type annotations accepts every array.

**Differences from numpy:** One variable holds arrays with one number of dimensions, so `np.squeeze(a)` needs `axis=`. A shape is a number or a `tuple`, not a list. Options that
change the type of the result, such as `keepdims`, are written out as `True` or `False`. An element is an ordinary number without methods: `round(x, 2)`, not `x.round(2)`. There is no `float16`: functions such as
`np.sqrt` give `float64` for arrays of `bool`, `int8` and `uint8`. The type of `k ** 2` for an array of `bool` is `int64`; in numpy it follows the value of the exponent (`int8` for the number 2). The sum of a whole array of unsigned numbers is an `int`. Complex numbers are written `np.complex128(1.0, 2.0)`;
of the functions in `np.linalg`, `inv`, `solve`, `det`, `slogdet` and `norm` accept them. The complete list is at the top of [numpy.cyp](../std/numpy.cyp).

**One expression, one loop:** `r = 3.0 * x * x + 2.0 * y * z` becomes one loop that makes one array, not one array for each operation, and `(x * y).sum()` makes no array at all. The results
are the same to the last bit. The command `check --explain` tells for every line whether it became one loop and, if it did not, why.

Matrix multiplication uses the widest vectors of the processor and all cores.

## `random`

Pseudo-random numbers, the same ones as in Python: the generator is the Mersenne Twister (MT19937) with Python's seeding and Python's algorithms, so a seed
gives the numbers of CPython 3.12 to the last bit, and every function takes as much from the generator as it does in Python. Not suitable for passwords and keys: for those use
`SystemRandom` or `os.urandom`.

| Name | What it does |
|---|---|
| `seed(a=None, version=2)` | starts the sequence anew. The seed is `None` (taken from the operating system), an integer of any size and sign, also a `BigInt`, a float, a string, or bytes |
| `random()` | a float from 0 to less than 1, with 53 random bits |
| `randint(a, b)` | an integer from a to b, both ends included |
| `randrange(start, stop=None, step=1)` | an element of `range(...)`; it accepts `BigInt` too, and so does `randint` |
| `getrandbits(k)`, `randbytes(n)` | a number of k bits, and n bytes |
| `choice(seq)` | an element of a list, a string or a `tuple` |
| `choices(population, weights=None, cum_weights=None, k=1)` | k elements that may repeat, with weights or cumulative weights if you want |
| `sample(population, k, counts=None)` | k elements from different positions; `counts` repeats each element a number of times |
| `shuffle(x)` | shuffles the list in place |
| `uniform(a, b)`, `triangular(low=0, high=1, mode=None)` | a float between a and b, and the triangular distribution |
| `gauss(mu=0, sigma=1)`, `normalvariate(mu=0, sigma=1)`, `lognormvariate(mu=0, sigma=1)` | the normal distribution, and the log-normal distribution |
| `expovariate(lambd=1)`, `gammavariate(alpha, beta)`, `betavariate(alpha, beta)`, `paretovariate(alpha)`, `weibullvariate(alpha, beta)`, `vonmisesvariate(mu, kappa)` | other distributions |
| `binomialvariate(n=1, p=0.5)` | the number of successes in n trials that each succeed with probability p |
| `getstate()`, `setstate(state)` | saves the state of the generator, and returns to it |
| `Random(x=None)` | an independent generator with all the functions above, and with `gauss_next`, `VERSION` and `.next_u64()` for sixty-four bits |
| `SystemRandom()` | numbers from the generator of the operating system; they cannot be repeated and take no seed: for keys and passwords |

```python
import random
random.seed(42)
print(random.random(), random.randint(1, 6), random.choice("abc"))
rng = random.Random("seed")
cards = list(range(10))
rng.shuffle(cards)
print(cards, rng.sample(range(100), 3), rng.gauss(0, 1))
print(rng.choices(["red", "green"], weights=[3, 1], k=4), rng.binomialvariate(10, 0.5))
```
```text
0.6394267984578837 1 c
[4, 1, 8, 7, 5, 9, 6, 3, 0, 2] [67, 66, 84] -1.1169322726283903
['red', 'green', 'red', 'red'] 5
```

The functions of the module share one generator. The compiler therefore rejects them inside `parallel` and `spawn`: give every task a generator of its own, such as `Random(seed + i)`
in round i; then the results do not change with the number of cores.

**Differences from Python:** `getrandbits` returns an `int`, so a result of 2 to the power 63 or more raises `OverflowError`; `next_u64()` returns all sixty-four bits,
and `BigInt.from_bytes(randbytes(n), "little")` is equal to `getrandbits(8 * n)` in Python. `getstate()` returns `(3, numbers, gauss_next)`, with a list of 625 numbers instead of a tuple.
`triangular` always returns a float, also where Python returns the end `low` as it is.

## `statistics`

Averages, spread, linear regression and the normal distribution. The data is anything that `for` can go through, of `int` or `float`.

| Name | What it does |
|---|---|
| `mean(data)`, `fmean(data, weights=...)` | the arithmetic mean, also with weights |
| `geometric_mean(data)`, `harmonic_mean(data)` | the geometric mean, and the harmonic mean |
| `median(data)`, `median_low(data)`, `median_high(data)`, `median_grouped(data, interval=1.0)` | the median in its variants |
| `mode(data)`, `multimode(data)` | the most frequent element, and all of the most frequent elements |
| `quantiles(data, n=4, method="exclusive")` | the points that divide the data into n equal parts |
| `variance(data)`, `stdev(data)` | the variance and the standard deviation of a sample |
| `pvariance(data)`, `pstdev(data)` | the same for the whole population |
| `covariance(x, y)`, `correlation(x, y, method="linear")` | the covariance, and the correlation (Pearson, or Spearman with `"ranked"`) |
| `linear_regression(x, y, proportional=False)` | the line closest to the points |
| `LinearRegression` | the result of the function above: `.slope` and `.intercept` |
| `NormalDist(mu=0, sigma=1)` | a normal distribution: `.mean`, `.stdev`, `.median`, `.mode`, `.variance`, `.pdf(x)`, `.cdf(x)`, `.inv_cdf(p)`, `.quantiles(n)`, `.zscore(x)`, `.overlap(other)`; `NormalDist.from_samples(data)` makes one from data. It accepts `+ - * /` |
| `StatisticsError` | an error in the data (an empty list, for example); it is a `ValueError` |

```python
import statistics as st
data = [2, 4, 4, 4, 5, 5, 7, 9]
print(st.mean(data), st.median(data), st.mode(data), st.pstdev(data), st.quantiles(data))
r = st.linear_regression([1, 2, 3], [2, 4, 6])
print(r.slope, r.intercept, round(st.NormalDist(100, 15).cdf(130), 4))
print(st.multimode([1, 1, 2, 2, 3]), sum([0.1] * 10))
```
```text
5.0 4.5 4 2.0 [4.0, 4.5, 6.5]
2.0 0.0 0.9772
[1, 2] 1.0
```

**Differences from Python:** Averages are always `float`: `mean([1, 3])` is `2.0`.

## `bigint`

Integers without a limit on their size. `int` in Cypra has 64 bits; if you need more, use `BigInt`.

| Name | What it does |
|---|---|
| `big(x, base=10)` | converts an `int`, a `float` or a string to `BigInt` |
| `BigInt(n)` | the type itself. It accepts `+ - * // % ** / & \| ^ ~ << >>` and the comparisons; the second operand may be an `int` |
| `.to_base(b)`, `.hex()`, `.bin()`, `.oct()` | the number as text in another base |
| `.bit_length()`, `.bit_count()`, `.is_small()` | the number of bits, the number of ones, and does it fit in an `int`? |
| `.to_bytes(length, byteorder="big", signed=False)` | converts it to bytes |
| `BigInt.parse(s, base=10)`, `BigInt.from_bytes(data, byteorder="big", signed=False)` | makes one from text or from bytes |
| `pow(b, e, m=...)`, `divmod(a, b)` | the power (with the remainder of the division by m), and the division with its remainder |
| `gcd(a, b)`, `lcm(a, b)`, `isqrt(n)` | the common divisor and multiple, and the integer square root |
| `factorial(n)`, `perm(n, k)`, `comb(n, k)` | the factorial, permutations, and combinations |

```python
from bigint import big
import bigint
n = big(2) ** 100 + 1
print(n, n % 1000, n > 5, len(str(bigint.factorial(50))))
print(big("123456789012345678901234567890") // 7, int(big(42)), big(255).to_base(16), bigint.pow(3, 200, 1000007))
print(sum([big(1), big(2)], big(0)))
```
```text
1267650600228229401496703205377 377 True 65
17636684144620811271604938270 42 ff 959082
3
```

**Differences from Python:** Write the big number first in a comparison (`n == 5`) and give `sum` a start value of its type. `pow(b, e, m)` works when `b` is a `BigInt`; `bigint.pow` and `bigint.divmod` also take an `int` and give a `BigInt`.
`int(n)` raises `OverflowError` if the number does not fit in 64 bits.

## `fractions`

Exact fractions: 1/3 stays 1/3, without rounding.

| Name | What it does |
|---|---|
| `Fraction(n, d=1)` | a fraction of two integers. It accepts `+ - * / // % **` and the comparisons |
| `fraction(x, d=...)` | converts an `int`, a `float` (exactly), a `BigInt`, or a string such as `"3/4"` and `"-1.25"` |
| `.numerator`, `.denominator` | the numerator and the denominator in lowest terms, both of type `BigInt` |
| `.floor()`, `.ceil()`, `.trunc()`, `.round()`, `.round_to(digits)` | rounding |
| `.limit_denominator(limit=1000000)` | the closest fraction whose denominator is not greater than the limit |
| `.is_integer()`, `.as_integer_ratio()` | is it an integer? and the numerator and the denominator together |
| `Fraction.parse(s)`, `Fraction.from_float(x)` | makes one from a string or from a float |

```python
from fractions import Fraction, fraction
x = Fraction(1, 3) + Fraction(1, 6)
print(x, x * 4, 1 - x, float(x), repr(x))
print(fraction(0.1).limit_denominator(100), fraction("3.125"), Fraction(7, 2).round())
```
```text
1/2 2 1/2 0.5 Fraction(1, 2)
1/10 25/8 4
```

**Differences from Python:** Write the fraction first in a comparison.

## `decimal`

Exact decimal numbers for money and accounting: `Decimal("0.1") + Decimal("0.2")` is exactly `0.3`. The precision is 28 digits and can be changed.

| Name | What it does |
|---|---|
| `Decimal(x)` | a number from a string, an `int`, a `float` or `(sign, digits, exponent)`. `+ - * / // % **`, comparisons, `round`, `int`, `float` and `f"{x:,.2f}"` work on it |
| `.quantize(exp, rounding)`, `.normalize()`, `.to_integral_value()`, `.to_integral()`, `.to_integral_exact()` | round to the digits of `exp`, remove the zeros at the end, and round to an integer |
| `.sqrt()`, `.exp()`, `.ln()`, `.log10()`, `.logb()`, `.fma(a, b)`, `.scaleb(n)`, `.remainder_near(x)` | the mathematical functions |
| `.is_nan()`, `.is_qnan()`, `.is_snan()`, `.is_infinite()`, `.is_finite()`, `.is_zero()`, `.is_signed()`, `.is_normal()`, `.is_subnormal()` | questions about the number |
| `.as_tuple()`, `.as_integer_ratio()`, `.adjusted()`, `.to_eng_string()`, `.to_big()` | its parts: the sign, the digits and the exponent; the fraction that is equal to it; engineering notation; and the conversion to `BigInt` |
| `.compare(x)`, `.max(x)`, `.min(x)`, `.copy_abs()`, `.copy_negate()`, `.copy_sign(x)`, `.same_quantum(x)`, `.from_float(f)` | comparing, and copying the sign |
| `getcontext()`, `setcontext(c)`, `localcontext(c)` | the current precision and rounding, and changing them inside a `with` only |
| `Context` | its fields are `prec`, `rounding`, `Emin`, `Emax`, `capitals` and `clamp`, its methods `.add`, `.subtract`, `.multiply`, `.divide`, `.power`, `.sqrt`, `.create_decimal`, `.copy` and `.Etiny` |
| `DefaultContext`, `BasicContext`, `ExtendedContext` | three ready-made contexts |
| `DecimalTuple` | the result of `as_tuple()`: `sign`, `digits` and `exponent` |
| `ROUND_*` | the ways of rounding: `ROUND_HALF_EVEN` (the usual one), `ROUND_HALF_UP`, `ROUND_DOWN`, `ROUND_UP`, `ROUND_CEILING`, `ROUND_FLOOR`, `ROUND_HALF_DOWN` and `ROUND_05UP` |
| `MAX_PREC`, `MAX_EMAX`, `MIN_EMIN` | the greatest precision, the greatest exponent and the smallest exponent |
| `DecimalException`, `InvalidOperation`, `DivisionByZero`, `Overflow`, `FloatOperation` | the exceptions |

```python
from decimal import Decimal, ROUND_HALF_UP, getcontext
price = Decimal("19.99")
total = (price * 3 * Decimal("1.15")).quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)
print(0.1 + 0.2, Decimal("0.1") + Decimal("0.2"), total)
getcontext().prec = 40
print(Decimal(2).sqrt(), Decimal(1) / 3)
```
```text
0.30000000000000004 0.3 68.97
1.414213562373095048801688724209698078570 0.3333333333333333333333333333333333333333
```

**Differences from Python:** There are no flags and no traps: division by zero and invalid operations always raise their exception. Mixing `Decimal` and `float` in one operation is an error
at compile time.

## `colorsys`

Conversion of colours between red, green and blue and other systems. All values are from 0 to 1.

| Name | What it does |
|---|---|
| `rgb_to_hsv(r, g, b)`, `hsv_to_rgb(h, s, v)` | hue, saturation and value |
| `rgb_to_hls(r, g, b)`, `hls_to_rgb(h, l, s)` | hue, lightness and saturation |
| `rgb_to_yiq(r, g, b)`, `yiq_to_rgb(y, i, q)` | the system of television |

```python
import colorsys
print(colorsys.rgb_to_hsv(0.2, 0.4, 0.4), [round(255 * c) for c in colorsys.hsv_to_rgb(0.5, 1, 1)])
```
```text
(0.5, 0.5, 0.4) [0, 255, 255]
```

## `collections`

More containers, in addition to `list`, `dict` and `set`.

| Name | What it does |
|---|---|
| `deque(items=[], maxlen=None)` | a queue that is fast at both ends |
| `.append(x)`, `.appendleft(x)`, `.extend(xs)`, `.extendleft(xs)`, `.insert(i, x)` | add at the end, at the beginning, or at a position |
| `.pop()`, `.popleft()`, `.remove(x)`, `.clear()` | remove |
| `.rotate(n=1)`, `.reverse()`, `.index(x)`, `.count(x)`, `.copy()`, `.to_list()`, `.maxlen` | rotate, reverse, search, copy, and the greatest length |
| `Counter(items=[])` | counts the elements; an element that is not there has the count 0. It accepts `+ - & \|` and the comparisons |
| `.most_common(n=None)`, `.total()`, `.elements()` | the most frequent elements, the sum of all counts, and the elements repeated as often as they were counted |
| `.update(xs)`, `.subtract(xs)`, `.get(x)`, `.pop(x)` | raise or lower the counts from any collection of elements, read a count, and remove it |
| `defaultdict(factory, items={})` | a dictionary that makes a missing value on `d[k]` with a function, which is `.default_factory` |
| `OrderedDict(pairs=[])` | a dictionary whose order can be changed: `.move_to_end(k, last=True)` and `.popitem(last=True)` |
| `.keys()`, `.values()`, `.items()`, `.setdefault(k, v)`, `.to_dict()` | as in `dict`, and the conversion to an ordinary `dict` |
| `namedtuple("Point", "x y", defaults=[0])` | a tuple whose elements have names: `p.x`, `p[0]`, `x, y = p`, `p._replace(x=1)` and `p._asdict()` |
| `ChainMap(*maps: dict[K, V])` | several dicts as one: a key is looked up in all of them, first come first served, and stored in the first one. settings = ChainMap(options, defaults). `.maps`, `.parents`; `.new_child(m: dict[K, V]? = None) -> ChainMap[K, V]`: the same with one more dict in front, for a nested scope |

```python
from collections import deque, Counter, defaultdict, OrderedDict, namedtuple
q = deque([1, 2, 3], maxlen=4)
q.append(4)
q.appendleft(0)                     # the greatest length is 4, so the last element drops out
print(q, q[0])
c = Counter("to be or not to be".split())
print(c.most_common(2), c["be"], c["zzz"])
groups = defaultdict(list)
for w in ["ab", "c", "de"]: groups[len(w)].append(w)
print(groups)
o = OrderedDict([("a", 1), ("b", 2)])
o.move_to_end("a")
print(o)
Point = namedtuple("Point", ["x", "y"])
p = Point(3, y=4)
x, y = p
print(p, p.x + p[1], x, p._replace(y=0), sorted([p, Point(1, 9)]))
```
```text
deque([0, 1, 2, 3], maxlen=4) 0
[('to', 2), ('be', 2)] 2 0
defaultdict(<class 'list'>, {2: ['ab', 'de'], 1: ['c']})
OrderedDict({'b': 2, 'a': 1})
Point(x=3, y=4) 7 3 Point(x=3, y=0) [Point(x=1, y=9), Point(x=3, y=4)]
```

**Differences from Python:** An empty container that nothing is put into needs its type (`deque[int]()`, `Counter[str]()`), and so does a parameter or a field. A named tuple is a `struct` whose elements can be read by number. There are no `UserDict`, `UserList` and `UserString`: write a class with a field.

## `dataclasses`

Classes for which you write only the fields. The compiler writes the rest: the constructor, printing and comparison.

| Name | What it does |
|---|---|
| `dataclass`, `@dataclass(order=True, frozen=True)` | above the class: comparison by the fields, ordering, and no changes after creation |
| `field(default=..., default_factory=list, init=True, repr=True, compare=True)` | settings of one field |
| `replace(obj, x=5)` | a copy with some fields changed |
| `asdict(obj)`, `astuple(obj)`, `is_dataclass(obj)` | the fields as a dictionary (all values of one type) or as a tuple, and is it one of these classes? |

```python
from dataclasses import dataclass, field, replace, astuple
@dataclass(order=True)
class Student:
    mark: int
    name: str = field(compare=False)
    tags: list[str] = field(default_factory=list, compare=False)
    def __post_init__(self): self.name = self.name.title()
a = Student(90, "ali")
b = replace(a, mark=70, name="sara")
print(a, a == Student(90, "omar"), min(a, b).name, astuple(b)[:2])
```
```text
Student(mark=90, name='Ali', tags=[]) True Sara (70, 'Sara')
```

## `itertools`

Lazy generators for building loops: a value is computed only when it is asked for.

| Name | What it does |
|---|---|
| `count(start=0, step=1)` | count without end |
| `cycle(items)`, `repeat(x, times=None)` | repeat the elements, or one value, without end or a number of times |
| `chain(a, b, ...)`, `chain_from_iterable(iterables)` | join several collections (up to 8) of one type, or everything inside a collection of collections |
| `islice(items, stop)`, `islice(items, start, stop, step=1)` | a slice of any collection or generator |
| `takewhile(f, items)`, `dropwhile(f, items)` | take as long as the condition is true, or skip as long as it is true |
| `filterfalse(f, items)`, `compress(items, selectors)` | the elements that do not meet the condition, and the elements whose counterpart is true |
| `accumulate(items, func=add, initial=...)` | the running totals |
| `groupby(items, key=...)` | pairs of (the key, the list of equal elements that follow each other) |
| `pairwise(items)`, `batched(items, n)` | every element with its neighbour, and division into tuples of n elements (with `strict=True` it must come out even) |
| `zip_longest(a, b, fillvalue=...)` | like `zip`, but until the end of the longest |
| `starmap(f, pairs)` | `f(a, b)` for every pair |
| `product(a, b, ...)`, `product(xs, repeat=n)` | all combinations of elements from several collections |
| `permutations(items, r=None)` | all orders |
| `combinations(items, r)`, `combinations_with_replacement(items, r)` | all selections regardless of order, and those in which an element may repeat |
| `tee(items, n: int = 2)` | n independent iterators over the same items: a, b = tee(lines). What one has read is remembered for the others |

```python
from itertools import count, islice, chain, combinations, groupby, accumulate, product, zip_longest
print(list(islice(count(10, 5), 3)), list(chain([1], (2, 3))), [a + b for a, b in combinations("abc", 2)])
print([(k, len(g)) for k, g in groupby("aabccc")], list(accumulate([1, 2, 3])))
print(list(product([1, 2], "xy")), list(zip_longest([1, 2], [3])))
```
```text
[10, 15, 20] [1, 2, 3] ['ab', 'ac', 'bc']
[('a', 2), ('b', 1), ('c', 3)] [1, 3, 6]
[(1, 'x'), (1, 'y'), (2, 'x'), (2, 'y')] [(1, 3), (2, None)]
```

**Differences from Python:** `combinations` and `permutations` give lists, because the size of a tuple is part of its type; `for a, b in ...` works. `product(a, b)` gives tuples for up to 4 inputs, otherwise lists. `groupby` gives each group as a complete list. `zip_longest` gives values that may be `None`, unless there is a `fillvalue`. A `range()` that is passed as an argument becomes a list; use `count()` for long ones.

## `functools`

Functions that work on functions.

| Name | What it does |
|---|---|
| `reduce(f, items, initial=...)` | applies f to the elements one after the other |
| `partial(f, a)` | a function of one parameter: `f(a, b)` with a fixed |
| `cache(f)` | remembers the results of f. The result has `hits`, `misses`, `cache_len()` and `cache_clear()` |
| `lru_cache(f, maxsize=128)` | the same with a limited number of results; the one that was not used for the longest time drops out |
| `cmp_to_key(compare)` | turns a comparison function into a `key=` for sorting |
| `CacheInfo` | what `cache_info()` returns. `.currsize` |
| `update_wrapper(wrapper, wrapped)` | accepted; a function has no attributes to copy |
| `cached_property(func)` | above a method; it belongs to the language, like @property |
| `total_ordering(cls)` | above a class with __eq__ and one of `<`, `<=`, `>`, `>=`: adds the other three, which call these two as in Python. Without it, `a <= b` is `not b < a` |
| `wraps(f)` | @wraps(f) is accepted above a wrapper; a function has no attributes to copy, so it does nothing |

```python
from functools import reduce, partial, cache, cmp_to_key
print(reduce(lambda a, b: a * b, [1, 2, 3, 4]))
def power(base: int, exp: int) -> int: return base ** exp
print(list(map(partial(power, 2), [1, 2, 3])))
def slow(x: int) -> int:
    print("computing", x)
    return x * x
fast = cache(slow)
print(fast(3), fast(3), fast.hits)
print(sorted(["ccc", "a", "bb"], key=cmp_to_key(lambda a, b: len(a) - len(b))))
```
```text
24
[2, 4, 8]
computing 3
9 9 1
['a', 'bb', 'ccc']
```

**Differences from Python:** A cached function with several parameters has one table for every combination of argument types and forgets nothing; `maxsize` matters for functions of one declared parameter. `singledispatch` does not exist: use `isinstance()`, which is decided while compiling.

## `operator`

The operators as functions, to be passed to `sorted`, `map` and `reduce`.

| Name | What it does |
|---|---|
| `itemgetter(i)`, `itemgetter(i, j)` | a function that takes element number i (or the key i) from every value, or a tuple of several elements |
| `attrgetter("name")`, `attrgetter("a", "b")` | a function that takes one field or several fields; the names are written as constant strings |
| `add`, `sub`, `mul`, `truediv`, `floordiv`, `mod`, `pow`, `matmul` | `+`, `-`, `*`, `/`, `//`, `%`, `**` and `@` |
| `neg`, `pos`, `abs`, `inv`, `invert`, `not_`, `truth` | the operators on one value |
| `and_`, `or_`, `xor`, `lshift`, `rshift` | the operators on bits |
| `eq`, `ne`, `lt`, `le`, `gt`, `ge`, `is_`, `is_not` | the comparisons |
| `concat`, `contains`, `getitem`, `setitem`, `delitem`, `countOf`, `indexOf` | joining, searching, and reading, writing and deleting in a container |
| `iadd(a, b)`, `isub(a, b)`, `imul(a, b)`, `iand(a, b)`, `ior(a, b)`, `ixor(a, b)` | `+=`, `-=`, `*=`, `&=`, `|=` and `^=`; the result is returned |
| `index(a) -> int` | the number as an `int` |
| `call(f, *args, **kwargs)` | calls f with these arguments |
| `methodcaller(name, a=..., b=...)` | a function that calls the method of this name on its argument |

```python
from operator import itemgetter, attrgetter, mul
from functools import reduce
rows = [("b", 2), ("a", 3), ("c", 1)]
print(sorted(rows, key=itemgetter(1)), max(rows, key=itemgetter(0)), reduce(mul, [2, 3, 4]))
```
```text
[('c', 1), ('b', 2), ('a', 3)] ('c', 1) 24
```

## `contextlib`

Tools for the `with` statement.

| Name | What it does |
|---|---|
| `contextmanager` | written as `@contextmanager` above a generator, makes it usable in `with`: what stands before `yield` runs on entry, and what stands after it on exit |
| `suppress(A, B)` | ignores these exceptions |
| `closing(thing)`, `.thing` | calls `thing.close()` on exit |
| `nullcontext(x)`, `.enter_result` | does nothing, and the variable is x |
| `redirect_stdout` | what is printed inside the block goes to a file or an `io.StringIO()` |
| `AbstractContextManager` | base classes that say what a class is for |
| `ExitStack` | several things that have to be closed: enter_context(cm), callback(f, args) and push(f); they run in reverse order at the end. `.callback(func, *args, **kwds)`, `.enter_context(cm)`, `.pop_all() -> ExitStack` |
| `chdir` | the current directory inside of the block. `.path` |

```python
from contextlib import contextmanager, suppress
@contextmanager
def tag(name):
    print(f"<{name}>")
    try: yield name.upper()
    finally: print(f"</{name}>")
with tag("b") as t: print(t)
with suppress(ValueError): print(int("x"))
```
```text
<b>
B
</b>
```

## `heapq`

A priority queue inside an ordinary list: `h[0]` is always the smallest.

| Name | What it does |
|---|---|
| `heapify(xs)` | turns the list into a heap |
| `heappush(heap, item)`, `heappop(heap)` | add an element, and take out the smallest |
| `heappushpop(heap, item)`, `heapreplace(heap, item)` | add and then take out, and take out and then add, in one step |
| `nsmallest(n, xs, key=...)`, `nlargest(n, xs, key=...)` | the n smallest elements, and the n largest |
| `merge(a, b, ..., key=..., reverse=False)` | merges sorted collections, lazily |

```python
import heapq
tasks: list[(int, str)] = []
for p, name in [(2, "write"), (1, "read"), (3, "sleep")]: heapq.heappush(tasks, (p, name))
while tasks: print(heapq.heappop(tasks), end=" ")
print(heapq.nlargest(2, [5, 1, 8]), list(heapq.merge([1, 4], [2, 3])))
```
```text
(1, 'read') (2, 'write') (3, 'sleep') [8, 5] [1, 2, 3, 4]
```

## `bisect`

Fast binary search in a sorted list.

| Name | What it does |
|---|---|
| `bisect_left(a, x, lo=0, hi=None, key=...)` | the first position where x can be put |
| `bisect_right(a, x, lo=0, hi=None, key=...)`, `bisect(...)` | the last position where x can be put |
| `insort_left(a, x, ...)`, `insort_right(a, x, ...)`, `insort(a, x, ...)` | puts x in its place, and the list stays sorted |

```python
from bisect import bisect_left, bisect_right, insort
xs = [10, 20, 20, 30]
insort(xs, 25)
print(xs, bisect_left(xs, 20), bisect_right(xs, 20))
print(["FDCBA"[bisect_right([60, 70, 80, 90], mark)] for mark in [55, 70, 99]])
```
```text
[10, 20, 20, 25, 30] 1 3
['F', 'C', 'A']
```

## `array`

A list of numbers of one type with a known size, as in binary data files. Ordinary lists in Cypra are stored like this anyway, so what you gain here are the names and the small types.

| Name | What it does |
|---|---|
| `array(typecode, initializer)`, `ArrayType` | `"i"`, `"l"` and `"q"` are integers, `"b"` and `"h"` small ones, a capital letter means unsigned, `"f"` and `"d"` are floats, `"u"` is characters |
| `.append(x)`, `.extend(xs)`, `.insert(i, x)`, `.pop(i)`, `.remove(x)`, `.reverse()`, `.index(x)`, `.count(x)` | as in lists |
| `.tolist()`, `.fromlist(xs)`, `.tobytes()`, `.frombytes(b)`, `.tofile(f)`, `.fromfile(f, n)` | conversion from and to lists, and from and to bytes and files |
| `.typecode`, `.itemsize`, `.byteswap()`, `.buffer_info()` | the type and the size of an element, reversing the order of the bytes, and the address and the length |
| `typecodes` | all letters that are known |

```python
from array import array
a = array("h", [1, -2, 300])
a.append(7)
print(a, a.itemsize, a.tobytes(), sum(a))
```
```text
array('h', [1, -2, 300, 7]) 2 b'\x01\x00\xfe\xff,\x01\x07\x00' 306
```

**Differences from Python:** The letter of the type is written in the call itself, because the type is known at compile time.

## `copy`

| Name | What it does |
|---|---|
| `copy(x)` | a new copy with the same elements |
| `deepcopy(x)` | a complete copy: everything inside is copied too, and an object that appears twice stays one object in the copy |
| `replace(x, **changes)` | a copy of a dataclass or a namedtuple with some fields changed |
| `Error` | the exception of the module |

```python
import copy
rows = [[1, 2], [3]]
a, b = copy.copy(rows), copy.deepcopy(rows)
rows[0].append(9)
print(a, b)
```
```text
[[1, 2, 9], [3]] [[1, 2], [3]]
```

A class can decide itself how it is copied, with the methods `__copy__` and `__deepcopy__(self, memo)`.

## `types`

| Name | What it does |
|---|---|
| `SimpleNamespace(**kwargs)` | a simple object with fields that you choose |
| `Namespace` | the class itself, as `argparse` returns it |
| `MappingProxyType(d)` | a view of a dictionary that cannot be written to |
| `NoneType` | the type of `None` |

```python
from types import SimpleNamespace
p = SimpleNamespace(x=1, name="a")
print(p, p.x + 5, p.name.upper())
```
```text
namespace(x=1, name='a') 6 A
```

**Differences from Python:** The fields can only be read and do not change after creation. For things that change write a class or a `dataclass`.

## `string`

Constants and simple templates. The everyday operations (`upper`, `split`...) are methods of the string itself and do not need this module.

| Name | What it does |
|---|---|
| `ascii_lowercase`, `ascii_uppercase`, `ascii_letters` | the small English letters, the capital ones, and all of them |
| `digits`, `hexdigits`, `octdigits` | the decimal, hexadecimal and octal digits |
| `punctuation`, `whitespace`, `printable` | punctuation, white space, and everything that can be printed |
| `capwords(s, sep=None)` | makes the first letter of every word a capital |
| `Template(template)` | a text with places to be filled in, such as `$name` or `${name}`; its text is in `.template` |
| `.substitute(d)`, `.safe_substitute(d)` | fills in from a dictionary; the second one leaves missing names as they are |
| `.get_identifiers()`, `.is_valid()` | the names of the places, and is the template correct? |
| `Formatter` | "...".format() as an object. `.format(format_string: str, *args, **kwargs) -> str` |

```python
import string
print("x" in string.ascii_letters, string.digits, string.capwords("hello big   world"))
t = string.Template("Dear $name, you owe ${sum}$$")
print(t.substitute({"name": "Ali", "sum": "5"}), t.get_identifiers())
```
```text
True 0123456789 Hello Big World
Dear Ali, you owe 5$ ['name', 'sum']
```

## `textwrap`

Dividing paragraphs into lines, and adding or removing indentation.

| Name | What it does |
|---|---|
| `wrap(text, width=70, ...)` | a list of lines, none of them longer than `width` |
| `fill(text, width=70, ...)` | the same as one text |
| `shorten(text, width, placeholder=" [...]")` | shortens the text and puts a mark at its end |
| `dedent(text)` | removes the indentation that all lines have in common |
| `indent(text, prefix, predicate=...)` | puts a prefix before every line that is not empty, or before those that the condition selects |
| `TextWrapper(...)` | the settings in one object, which has `.wrap(text)` and `.fill(text)` |

The settings (for `wrap`, `fill` and `TextWrapper`): `width`, `initial_indent`, `subsequent_indent`, `expand_tabs`, `tabsize`, `replace_whitespace`, `drop_whitespace`, `break_long_words`, `break_on_hyphens`,
`fix_sentence_endings`, `max_lines`, `placeholder`. They mean the same as in Python.

```python
import textwrap
for line in textwrap.wrap("The quick brown fox jumps over the lazy dog.", width=20): print(line)
print(textwrap.shorten("Hello big wide world", width=15))
print(textwrap.indent("one\ntwo", "> "))
```
```text
The quick brown fox
jumps over the lazy
dog.
Hello big [...]
> one
> two
```

## `re`

Regular expressions with the syntax of Python and with the same results.

| Name | What it does |
|---|---|
| `search(pattern, s, flags=0)` | the first match anywhere, or `None` |
| `match(pattern, s, flags=0)`, `fullmatch(pattern, s, flags=0)` | a match at the beginning of the text, and a match of the whole text |
| `findall(pattern, s, flags=0)` | a list of strings: all matches (or group 1 if the pattern has one group) |
| `findall_groups(pattern, s, flags=0)` | the groups of every match, as a list of lists |
| `finditer(pattern, s, flags=0)` | all matches as `Match` objects, lazily |
| `sub(pattern, repl, s, count=0, flags=0)`, `subn(...)` | replaces by a text or by a function; the second one also returns the count |
| `split(pattern, s, maxsplit=0, flags=0)` | splits the text at the matches |
| `escape(s)` | a pattern that matches exactly this text |
| `compile(pattern, flags=0)` | prepares a pattern that is used often; the result is a `Pattern` |
| `Pattern` | has all the functions above without the first parameter: `.search(s)`, `.match(s)`, `.sub(repl, s)`..., and also `.pattern`, `.flags`, `.groups`, `.groupindex`. The other fields are internal: `code tab wide sets slots ids refs prefix first anchored fast id asked frame final` |
| `Match` | one match: `.group(g=0)`, `.groups()`, `.groupdict()`, `.start(g=0)`, `.end(g=0)`, `.span(g=0)`, `.expand(template)`, `.string`, `.re`, `.lastindex`, `.lastgroup` (`spans` and `last` are internal) |
| `Match.get` | like `group`, but `None` if the group took no part in the match |
| `I`, `IGNORECASE`, `M`, `MULTILINE`, `S`, `DOTALL`, `X`, `VERBOSE`, `A`, `ASCII` | the flags: no difference between capital and small letters, `^ $` for every line, the dot also matches the end of a line, a pattern with spaces and comments, and English letters only |
| `error` | a pattern that is not correct: `.msg`, `.pattern` and `.pos` (the position) |

```python
import re
if m := re.search(r"(\w+)@(\w+)\.com", "mail bob@site.com now"):
    print(m.group(), m.group(1), m.start(), m.groups())
print(re.findall(r"\d+", "a1b22"), re.sub(r"\s+", " ", "a   b \t c"), re.split(r"[,;]\s*", "a, b;c"))
word = re.compile(r"(?P<first>\w)\w*")
print(word.sub(lambda m: m.group("first").upper(), "ab cd"), re.findall_groups(r"(\w)=(\d)", "a=1 b=2"))
```
```text
bob@site.com bob 5 ['bob', 'site']
['1', '22'] a b c ['a', 'b', 'c']
A C [['a', '1'], ['b', '2']]
```

**Differences from Python:** `group(n)` is always a string, `""` if the group took no part (use `get(n)` to tell the two cases apart). `groups()` is a list. For a pattern with more than one group use `findall_groups` instead of `findall`.
The most recent patterns are kept automatically as in Python; `compile` before a loop saves looking them up.

## `difflib`

The differences between two texts or lists, and the words closest to a word.

| Name | What it does |
|---|---|
| `SequenceMatcher(isjunk, a, b, autojunk)`, `Matcher` | compares two sequences; `.ratio()` is the similarity from 0 to 1, `.quick_ratio()` and `.real_quick_ratio()` are fast upper bounds of it |
| `.get_opcodes()`, `.get_grouped_opcodes(n)`, `.get_matching_blocks()`, `.find_longest_match()` | the steps that turn the first into the second, the equal parts, and the longest of them |
| `.set_seqs(a, b)`, `.set_seq1(a)`, `.set_seq2(b)`, `.bpopular` | change the sequences `a` and `b`, and the frequent elements that were ignored |
| `Match` | an equal part: `a` and `b` are its places and `size` is its length |
| `get_close_matches(word, possibilities, n=3, cutoff=0.6)` | the closest words |
| `unified_diff(a, b, fromfile, tofile)`, `context_diff(...)`, `ndiff(a, b)` | the differences between two lists of lines, in the usual forms |
| `Differ`, `restore(delta, which)` | `.compare(a, b)` as in `ndiff`, and getting one of the two texts back from its output |
| `IS_LINE_JUNK(line)`, `IS_CHARACTER_JUNK(ch)` | which lines and characters are ignored |

```python
import difflib
print(difflib.get_close_matches("appel", ["ape", "apple", "peach"]), difflib.SequenceMatcher(None, "abcd", "bcde").ratio())
for line in difflib.unified_diff(["one", "two"], ["one", "three"], "old", "new", lineterm=""): print(line)
```
```text
['apple', 'ape'] 0.75
--- old
+++ new
@@ -1,2 +1,2 @@
 one
-two
+three
```

There is no `HtmlDiff`.

## `pprint`

Prints nested data on well-arranged lines.

| Name | What it does |
|---|---|
| `pprint(x, stream=None, indent=1, width=80, depth=None, compact=False, sort_dicts=True, underscore_numbers=False)` | prints the value; dictionaries are sorted by their keys |
| `pp(x)` | the same without sorting the dictionaries |
| `pformat(x)` | the same text without printing it |
| `PrettyPrinter` | the same options kept in an object: `.pprint(x)` and `.pformat(x)` |
| `saferepr(x)`, `isreadable(x)`, `isrecursive(x)` | the text of a value, can it be read again, and does it contain itself? |

```python
from pprint import pprint
pprint({"name": "Cypra", "tags": ["fast", "simple", "native"], "sizes": {"x": 1, "y": [1, 2, 3]}}, width=40)
```
```text
{'name': 'Cypra',
 'sizes': {'x': 1, 'y': [1, 2, 3]},
 'tags': ['fast', 'simple', 'native']}
```

## `html`

| Name | What it does |
|---|---|
| `escape(s, quote=True)` | makes a text safe inside an HTML page |
| `unescape(s)` | turns `&lt;`, `&eacute;`, `&#x41;` and all names of HTML 5 back into their characters |

```python
import html
print(html.escape('<a href="x">'), html.unescape("&lt;caf&eacute;&gt;"))
```
```text
&lt;a href=&quot;x&quot;&gt; <café>
```

## `shlex`

| Name | What it does |
|---|---|
| `split(s, comments=False, posix=True)` | splits a command line as a shell does, with its quotation marks |
| `quote(s)`, `join(words)` | the opposite: a word or a list of words, written safely |

```python
import shlex
print(shlex.split("cp 'my file.txt' /tmp"), shlex.join(["echo", "a b"]))
```
```text
['cp', 'my file.txt', '/tmp'] echo 'a b'
```

## `keyword`

| Name | What it does |
|---|---|
| `iskeyword(s)`, `issoftkeyword(s)` | is the name reserved in Python? |
| `kwlist`, `softkwlist` | the two complete lists |

```python
import keyword
print(keyword.iskeyword("for"), keyword.iskeyword("name"), len(keyword.kwlist))
```
```text
True False 35
```

## `json`

Reading and writing JSON.

| Name | What it does |
|---|---|
| `loads(text)`, `load(f)` | from a string, bytes or an open file to a `Value`, or directly to the type that the program asks for: `p: Point = json.loads(text)` or `json.loads[Point](text)` |
| `parse(text)` | a `Node`: a document that is only read. It takes less time and memory than `loads()`, because a number or a text is made when it is asked for |
| `Node` | `n["key"]`, `n[0]`, `.get(key)`, `in`, `len()`, loops over an array, `.items()` of an object, `.kind()`, `.is_null()`, `.as_int()`, `.as_float()`, `.as_str()`, `.as_bool()`, and `.value()`, which makes the `Value`. When an object has a name twice, the first one counts |
| `dumps(value, indent=None, sort_keys=False, ensure_ascii=True, allow_nan=True, separators=None)` | to a string. `sort_keys` sorts numbers by their size; where the values of a dict have several types, and for an object with fields, the keys of the dicts in it are texts already: they are sorted as such, and `allow_nan=False` does not look at them. An object or a date as a key is written as its text, where Python raises `TypeError` |
| `dump(value, f, ...)` | to a file, with the same options |
| `of(x)` | makes a `Value` from data of Cypra, to mix different types |
| `Value` | a JSON value. It is an `enum`: `Null`, `Bool(b)`, `Int(n)`, `Float(x)`, `Str(s)`, `Bytes(b)`, `List(items)` or `Obj(fields)` |
| `.as_int()`, `.as_float()`, `.as_str()`, `.as_bool()`, `.as_bytes()`, `.as_list()`, `.as_obj()` | the value with its type, or `TypeError` if it has another type |
| `.get(key)` | the value of a key, or `None` if there is none. `v["key"]` and `v[0]` give direct access. The keys are texts: a number is never found. In a program that makes a `Value` from a dict with numbers as keys, it is a `TypeError` where the object has the text of the number as a key |
| `.kind()`, `.is_null()`, `.keys()`, `.values()`, `.items()` | the name of the type, is it `null`, and the contents of the object. `v is None` is true for `null`, too, and `v.get(name) is None` for a name that is missing and for one that is `null` |
| `.append(x)`, `.extend(more)`, `.insert(index, x)`, `.remove(x)`, `.reverse()`, `.sort(key=None, reverse=False)`, `.index(x)`, `.count(x)` | the methods of the list inside; `AttributeError` if the value is no list |
| `.pop(key, default)`, `.update(other)`, `.setdefault(key, default=None)`, `.clear()`, `.copy()` | the methods of the dict inside, or of the list where it has them |
| `JSONDecoder()` | for a text with several values: `.decode(s)`, and `.raw_decode(s, idx=0)`, which returns the value and the position after it |
| `JSONDecodeError` | a text that is not correct: `.msg`, `.doc`, `.pos`, `.lineno`, `.colno`. It is a `ValueError` |

```python
import json
v = json.loads('{"name": "Ali", "tags": ["a", "b"], "age": 30}')
print(v["name"].as_str(), v["age"].as_int() + 1, [t.as_str() for t in v["tags"]])
print(v.get("port")?.as_int() ?? 8080, "age" in v, v["tags"].kind())
v["ok"] = True
print(v)

class User:
    name: str
    age: int
    def to_json(self) -> json.Value: return json.of({"name": json.of(self.name), "age": json.of(self.age)})
print(json.dumps([User("Zoë", 25)], ensure_ascii=False), json.dumps({"n": [1, 2]}, separators=(",", ":")))
try: json.loads("[1, 2")
except json.JSONDecodeError as e: print(e)

struct Point:
    x: float
    y: float
    name: str = "-"
points: list[Point] = json.loads('[{"x": 1, "y": 2.5}, {"y": 0, "x": 3, "name": "b"}]')
print(points[0].x + points[1].x, points[0].name, json.dumps(points[1]))
try: points = json.loads('[{"x": 1}]')
except json.JSONDecodeError as e: print(e)

doc = json.parse('{"points": [{"x": 1.5}, {"x": 2}], "unit": "m"}')
print(sum(p["x"].as_float() for p in doc["points"]), doc["unit"].as_str(), "z" in doc)
```
```text
Ali 31 ['a', 'b']
8080 True array
{'name': 'Ali', 'tags': ['a', 'b'], 'age': 30, 'ok': True}
[{"name": "Zoë", "age": 25}] {"n":[1,2]}
Expecting ',' delimiter: line 1 column 6 (char 5)
4.0 - {"x": 3.0, "y": 0.0, "name": "b"}
Missing 'y' of Point: line 1 column 10 (char 9)
3.5 m False
```

**Differences from Python:** The result is a `Value`. It can be indexed, compared and calculated with like the data in Python, and becomes plain data where a `str`, `int`, `float` or `bool` is expected: `name: str = v["name"]`. `as_int()` and its siblings do the same explicitly, or use `match`. A dictionary or list with values of different types is a `Value` by itself. An object is written with its fields,
or as what its method `to_json` returns if it has one. Reading into a type is faster, because no values are built in between: extra names in the text are ignored, a field without a default value must be there, and a class with its own `__init__` cannot be read like this. A number that does not fit in 64 bits becomes a `Float`. A value of type `T?` is written as `null` if it is `None`.

## `csv`

CSV files, the text format for tables.

| Name | What it does |
|---|---|
| `reader(source, delimiter=",", ...)` | the rows of a file, a text or lines; every row is a `list[str]` |
| `DictReader(source, fieldnames=None, restval="", ...)` | the rows as dictionaries, with the names from the first line |
| `DictRows` | the result of the function above: `.fieldnames`, `.rows`, `.restval` |
| `writer(f, ...)` | writes to a file: `.writerow(row)`, `.writerows(rows)` |
| `DictWriter(f, fieldnames, restval="", extrasaction="raise", ...)` | writes dictionaries: `.writeheader()`, `.writerow(d)`, `.writerows(ds)` |
| `to_text(rows, ...)` | the resulting text without a file |
| `records(text, delimiter=",", ...)` | not in Python: the rows of a text with the same fields as `reader()`, but without memory for each of them. One `Record` serves for all rows and is valid until the next one comes |
| `Record` | `r[i]` and `.fields()` are texts that stay, `len(r)` is their number. `.text`, `.delim`, `.quote`, `.plain`, `.at`, `.next`, `.find()` belong to its inside |
| `QUOTE_MINIMAL`, `QUOTE_ALL`, `QUOTE_NONNUMERIC`, `QUOTE_NONE` | when to put quotation marks (`quoting`) |
| `Error` | data that cannot be read or written |

The options they share: `delimiter`, `quotechar`, `escapechar`, `doublequote`, `quoting`; for reading `skipinitialspace` and `strict`; for writing `lineterminator`. The file that is written to is `.file`.

```python
import csv
for row in csv.DictReader("name,age\nAli,30\n\"Zaki, Sara\",25\n"): print(row["name"], int(row["age"]) + 1)
with open("people.csv", "w", newline="") as f:
    w = csv.writer(f)
    w.writerow(["id", "note"])
    w.writerows([["1", "a, b"], ["2", "say \"hi\""]])
with open("people.csv") as f: print([row for row in csv.reader(f)])
```
```text
Ali 31
Zaki, Sara 26
[['id', 'note'], ['1', 'a, b'], ['2', 'say "hi"']]
```

**Differences from Python:** The fields that are read are always strings. A row to write is a tuple or a list; one with values of different types has to be written in the call: `w.writerow(["a", 1, 2.5])`. Lines end with `\r\n` as in Python, so open the file with `newline=""`. There are no registered dialects. `DictReader` drops fields beyond the header.

## `base64`

Converts bytes to a text that can be sent, and back.

| Name | What it does |
|---|---|
| `b64encode(data, altchars="+/")`, `b64decode(s, altchars="+/", validate=False)` | base64 |
| `standard_b64encode(data)`, `standard_b64decode(s)` | the same with the ordinary characters |
| `urlsafe_b64encode(data)`, `urlsafe_b64decode(s)` | with characters that are safe in links and file names |
| `b32encode(data)`, `b32decode(s, casefold=False)`, `b32hexencode(data)`, `b32hexdecode(s, casefold=False)` | base32 with two alphabets |
| `b85encode(data, pad=False)`, `b85decode(s)` | base85: four bytes in five characters |
| `a85encode(data, foldspaces=False, wrapcol=0, pad=False, adobe=False)`, `a85decode(s, foldspaces=False, adobe=False)` | the same in the form of Ascii85 |
| `b16encode(data)`, `b16decode(s, casefold=False)` | hexadecimal digits |
| `decodebytes(s: list[u8]) -> list[u8]` | the opposite of `encodebytes` |
| `encodebytes(s: list[u8]) -> list[u8]` | in lines of 76 characters, as in e-mails |

```python
import base64
print(base64.b64encode("héllo"), base64.b64decode("aMOpbGxv").decode(), base64.b16encode(b"\x00\xff"))
```
```text
b'aMOpbGxv' héllo b'00FF'
```

**Differences from Python:** Encoding also accepts a string and takes its bytes in UTF-8. The error is `binascii.Error`, a kind of `ValueError`.

## `binascii`

| Name | What it does |
|---|---|
| `hexlify(data, sep)`, `b2a_hex(data)` | the bytes as hexadecimal digits, in bytes |
| `unhexlify(s)`, `a2b_hex(s)` | the opposite |
| `b2a_base64(data, newline=True)`, `a2b_base64(s)` | base64 with a new line at the end, and back |
| `crc32(data, value=0)` | the checksum CRC-32 as in zip files |
| `Error`, `Incomplete` | a text that is not valid |

```python
import binascii
print(binascii.hexlify(b"code"), binascii.unhexlify("41ff"), binascii.crc32(b"hello"))
```
```text
b'636f6465' b'A\xff' 907060870
```

## `struct`

Reads and writes binary records, as in image files and network protocols.

| Name | What it does |
|---|---|
| `pack(format, *values)` | the values as bytes |
| `unpack(format, data)` | a tuple with the values, each with its own type |
| `pack_into(format, buffer, offset, *values)`, `unpack_from(format, data, offset=0)` | inside larger data |
| `iter_unpack(format, data)` | records that follow each other |
| `calcsize(format)` | the size of the record |
| `Struct(format)`, `Packer` | a format that is kept: `.pack`, `.unpack`, `.pack_into`, `.unpack_from`, `.iter_unpack`, `.size` and `.format` |
| `error` | data that does not fit the format |

The first character of the format is the order of the bytes: `<` little end first, `>` and `!` big end first, `=` the order of the machine without padding, `@` the order of the machine with its padding.

```python
import struct
data = struct.pack("<IhB4s", 7, -2, 255, b"abcd")
print(data, struct.calcsize("<IhB4s"))
number, small, byte, text = struct.unpack("<IhB4s", data)
print(number + 1, small, byte, text)
```
```text
b'\x07\x00\x00\x00\xfe\xff\xffabcd' 11
8 -2 255 b'abcd'
```

**Differences from Python:** The format is a string written in the call, so the compiler knows the types of the result and finds mistakes in the format before the program runs.

## `zlib`

Compresses data with the deflate method, written in Cypra.

| Name | What it does |
|---|---|
| `compress(data, level=-1, wbits=15)`, `decompress(data, wbits=15)` | compress and decompress. A negative `wbits` means no wrapper, and 31 the wrapper of gzip |
| `compressobj(level, method, wbits)`, `Compress` | compress in parts: `.compress(part)`, then `.flush()` |
| `decompressobj(wbits)`, `Decompress` | decompress in parts: `.decompress(part, max_length)`, `.flush()`, `.eof`, `.unused_data` and `.unconsumed_tail` |
| `crc32(data, value=0)`, `adler32(data, value=1)` | two checksums, to make sure that data is intact |
| `error` | damaged data |
| `Z_*`, `DEFLATED`, `MAX_WBITS`, `DEF_BUF_SIZE`, `DEF_MEM_LEVEL` | constants for the levels and methods |
| `.copy() -> Decompress` | of `Decompress` |
| `.copy() -> Compress` | of `Compress` |

```python
import zlib
data = b"data " * 200
small = zlib.compress(data)
print(len(data), len(small) < 40, zlib.decompress(small) == data, zlib.crc32(data))
```
```text
1000 True True 161298036
```

Every zlib program can open the compressed data. The bytes are the same as those of Python, except at level 0.

## `gzip`

| Name | What it does |
|---|---|
| `open(path, mode="rb")` | a file `x.gz`; `"rt"` and `"wt"` for text, `"rb"` and `"wb"` for bytes. It has the methods of files |
| `compress(data, compresslevel=9)`, `decompress(data)` | in memory |
| `GzipFile` | the file itself: `.name`, `.mode` and `.close()` |
| `BadGzipFile` | the file is not gzip, or it is damaged |

```python
import gzip, os
with gzip.open("log.gz", "wt") as f: f.write("line 1\nline 2\n")
with gzip.open("log.gz", "rt") as f: print(f.read().splitlines())
os.remove("log.gz")
print(gzip.decompress(gzip.compress(b"abc")))
```
```text
['line 1', 'line 2']
b'abc'
```

## `zipfile`

| Name | What it does |
|---|---|
| `ZipFile(file, mode="r", compression=ZIP_STORED)` | an archive for reading, writing `"w"` or appending `"a"`, from a file or from `io.BytesIO` |
| `.write(path, arcname)`, `.writestr(name, data)`, `.mkdir(name)` | add a file, a text or bytes, or a folder |
| `.namelist()`, `.infolist()`, `.getinfo(name)`, `.printdir()`, `.filelist` | the contents |
| `.read(name)`, `.open(name)`, `.extract(name, path)`, `.extractall(path)`, `.testzip()` | reading, extracting and testing |
| `.close()`, `.filename`, `.mode`, `.comment`, `.compression`, `.compresslevel` | closing, and information about the archive |
| `ZipInfo` | information about a file: `filename`, `file_size`, `compress_size`, `date_time`, `compress_type`, `CRC`, `comment`, `extra`, `external_attr`, `flag_bits`, `create_system`, `create_version`, `extract_version`, `header_offset` and `.is_dir()` |
| `ZipExtFile` | what `.open(name)` returns: like a file for reading, with `.name` and `.close()` |
| `is_zipfile(path)` | is it an archive? |
| `ZIP_*` | the methods of compression; `ZIP_STORED` and `ZIP_DEFLATED` work |
| `BadZipFile`, `LargeZipFile` | the exceptions |

```python
import io, zipfile
box = io.BytesIO()
with zipfile.ZipFile(box, "w", zipfile.ZIP_DEFLATED) as z:
    z.writestr("a.txt", "hello " * 100)
    z.writestr("data/b.bin", b"\x01\x02")
with zipfile.ZipFile(box) as z:
    print(z.namelist(), z.read("data/b.bin"), z.getinfo("a.txt").file_size)
```
```text
['a.txt', 'data/b.bin'] b'\x01\x02' 600
```

**Differences from Python:** No passwords, no `ZIP_BZIP2` and `ZIP_LZMA`, and no archives above 4 gigabytes.

## `configparser`

Configuration files, `x.ini`.

| Name | What it does |
|---|---|
| `ConfigParser(...)`, `RawConfigParser` | the reader; the second one does not interpret `%(name)s` |
| `.read(path)`, `.read_string(text)`, `.read_file(f)`, `.read_dict(d)` | from a file, a text or a dictionary |
| `.sections()`, `.has_section(s)`, `.add_section(s)`, `.remove_section(s)`, `.default_section` | the sections |
| `.options(s)`, `.items(s)`, `.has_option(s, o)`, `.remove_option(s, o)`, `.keys()`, `.values()`, `.defaults()`, `.optionxform(name)` | the options |
| `.get(s, o, fallback)`, `.getint(...)`, `.getfloat(...)`, `.getboolean(...)`, `.set(s, o, value)` | the values; also `cfg["server"]["port"]` |
| `.write(f)` | writes to a file |
| `SectionProxy` | one section: `cfg["server"]`. It has `.name`, `.parser` and the same methods for reading |
| `Interpolation`, `BasicInterpolation`, `ExtendedInterpolation` | whether `%(name)s` or `${name}` is replaced |
| `DEFAULTSECT`, `MAX_INTERPOLATION_DEPTH` | two constants |
| `Error`, `NoSectionError`, `NoOptionError`, `DuplicateSectionError`, `DuplicateOptionError`, `ParsingError`, `MissingSectionHeaderError`, `InterpolationError`, `InterpolationDepthError`, `InterpolationMissingOptionError`, `InterpolationSyntaxError` | the exceptions |

```python
import configparser
cfg = configparser.ConfigParser()
cfg.read_string("""
[server]
host = localhost
port = 8080
debug = yes
url = http://%(host)s:%(port)s/
""")
print(cfg["server"]["url"], cfg.getint("server", "port") + 1, cfg.getboolean("server", "debug"), cfg.get("server", "x", fallback="-"))
```
```text
http://localhost:8080/ 8081 True -
```

## `mimetypes`

| Name | What it does |
|---|---|
| `guess_type(url)`, `guess_file_type(path)` | the type of a file by its name, such as `("text/html", None)` |
| `guess_extension(type)`, `guess_all_extensions(type)` | the extension for a type |
| `add_type(type, ext)`, `init()`, `inited` | add a type |
| `types_map`, `common_types`, `suffix_map`, `encodings_map` | the tables |

```python
import mimetypes
print(mimetypes.guess_type("page.html"), mimetypes.guess_type("a.tar.gz"), mimetypes.guess_extension("image/png"))
```
```text
('text/html', None) ('application/x-tar', 'gzip') .png
```

The tables are fixed inside the module. They are not read from the system as Python does.

## `secrets`

Random numbers for security: passwords and tokens. They come from the operating system.

| Name | What it does |
|---|---|
| `token_hex(n)`, `token_bytes(n)`, `token_urlsafe(n)` | a random token of n bytes |
| `choice(xs)`, `randbelow(n)`, `randbits(k)` | choose an element, a number less than n, and a number of k bits |
| `compare_digest(a, b)` | a comparison whose duration reveals nothing |
| `SystemRandom` | a class with `.random`, `.randint`, `.randrange`, `.uniform`, `.choice`, `.shuffle` and `.sample` |
| `DEFAULT_ENTROPY` | the number of bytes when none is given |

```python
import secrets
token = secrets.token_hex(16)
print(len(token), secrets.randbelow(10) < 10, secrets.compare_digest(token, token))
```
```text
32 True True
```

## `hashlib`

Fingerprints (hashes) of data, all written in the language itself. If the processor has SHA instructions they are used automatically, and the result is the same on every processor.
Do not use `md5` and `sha1` for security, they have been broken.

| Name | What it does |
|---|---|
| `sha256(data=b"")`, `sha224(...)`, `sha384(...)`, `sha512(...)`, `sha1(...)`, `md5(...)` | a `Hash` object that begins with this data |
| `sha3_224(...)`, `sha3_256(...)`, `sha3_384(...)`, `sha3_512(...)` | the hashes of SHA-3 |
| `shake_128(...)`, `shake_256(...)` | a hash of the length that you want: `.digest(n)` and `.hexdigest(n)` |
| `blake2b(data=b"", digest_size=64, key=b"", salt=b"", person=b"", ...)`, `blake2s(...)` | a fast hash, with or without a key |
| `new(name, data=b"")` | the same by name, such as `"sha256"` |
| `Hash` | `.update(data)`, `.digest()`, `.hexdigest()`, `.copy()`, `.name`, `.digest_size`, `.block_size` |
| `pbkdf2_hmac(name, password, salt, iterations, dklen=None)` | a key from a password |
| `file_digest(file, digest="sha256")` | the hash of a file: its path, or a file opened for reading with `"rb"` |
| `sha256_hex(data)`, `sha512_hex(data)`, `sha1_hex(data)`, `md5_hex(data)` | the hash as text in one step, from a string or bytes |
| `algorithms_guaranteed`, `algorithms_available` | the names of the algorithms |

```python
import hashlib
h = hashlib.sha256(b"abc")
h.update(b"def")
print(h.hexdigest()[:16], hashlib.sha256_hex("abcdef") == h.hexdigest(), hashlib.md5_hex("text"))
print(hashlib.shake_128(b"abc").hexdigest(8), hashlib.blake2b(b"abc", digest_size=8, key=b"secret").hexdigest())
```
```text
bef57ec7f53a6d40 True 1cb251ec0d568de6a929b520c4aed8d1
5881092dd818bf5c ede225b2469e6ea8
```

**Differences from Python:** All objects are of the class `Hash`. The functions `*_hex`, and a path as the argument of `file_digest`, are additions of ours.

## `hmac`

Signs messages with a secret key, so that their origin can be checked.

| Name | What it does |
|---|---|
| `new(key, msg, digestmod)` | an `HMAC` object; `digestmod` is a name such as `"sha256"` or a function such as `hashlib.sha256` |
| `HMAC` | `.update(msg)`, `.digest()`, `.hexdigest()`, `.copy()`, `.name`, `.digest_size`, `.block_size` |
| `digest(key, msg, digestmod)` | the signature in one step |
| `compare_digest(a, b)` | a comparison whose duration does not reveal where the difference is |

```python
import hmac
h = hmac.new(b"key", b"message", "sha256")
print(h.hexdigest()[:16], hmac.compare_digest(h.digest(), hmac.digest(b"key", b"message", "sha256")))
```
```text
6e9ef29b75fffc5b True
```

## `uuid`

Unique identifiers of 128 bits.

| Name | What it does |
|---|---|
| `uuid4()` | random, the usual one |
| `uuid7()`, `uuid1()` | begins with the time, so that new ones sort after old ones; and one made from the current time |
| `uuid5(namespace, name)`, `uuid3(namespace, name)` | always the same for the same name (with sha1 or md5) |
| `UUID(text)` | from a text. It has `.hex`, `.bytes`, `.urn`, `.version`, `.time`, and its two halves `.hi` and `.lo` |
| `from_bytes(b)` | from 16 bytes |
| `NAMESPACE_DNS`, `NAMESPACE_URL`, `NAMESPACE_OID`, `NAMESPACE_X500` | the predefined name spaces |

```python
import uuid
id = uuid.uuid4()
print(len(str(id)), id.version, uuid.UUID(str(id)) == id)
print(uuid.uuid5(uuid.NAMESPACE_DNS, "python.org"))
```
```text
36 4 True
886313e1-3b8a-5372-9b90-0c9aee199e5d
```

**Differences from Python:** There is no field `int`, because 128 bits do not fit in that type.

## `datetime`

Date and time. All types here are small values (`struct`) that are copied and compared directly.

| Name | What it does |
|---|---|
| `datetime(year, month, day, hour=0, minute=0, second=0, microsecond=0, tzinfo=None)` | a date with a time |
| `datetime.now(tz=None)`, `datetime.today()`, `datetime.utcnow()` | now, and now in UTC |
| `datetime.strptime(s, fmt)`, `datetime.fromisoformat(s)` | from a text in a given format, and from the ISO format |
| `datetime.fromtimestamp(t, tz=None)`, `datetime.utcfromtimestamp(t)`, `datetime.fromordinal(n)`, `datetime.combine(d, t)` | from Unix time, from the number of the day, and from a date and a time |
| `.strftime(fmt)`, `.isoformat()`, `.ctime()` | to a text |
| `.date()`, `.time()`, `.timetz()` | the date alone, the time alone, and the time with its zone |
| `.timestamp()`, `.toordinal()` | Unix time in seconds, and the number of the day |
| `.astimezone(tz=None)`, `.with_tz(tz)`, `.utcoffset()`, `.tzname()`, `.tzinfo` | the time zone: convert the same moment, change only the zone, and information about it |
| `.weekday()`, `.isoweekday()`, `.isocalendar()` | the day of the week (Monday is 0, or 1), and the number of the week |
| `.timetuple()`, `.utctimetuple()` | the parts as a `time.struct_time`; the second one in UTC, and only for a `datetime` |
| `.replace(year=None, ...)` | a copy with some parts changed |
| `.year`, `.month`, `.day`, `.hour`, `.minute`, `.second`, `.microsecond` | the parts |
| `date(year, month, day)` | a date without a time: `date.today()`, `date.fromisoformat(s)`, `date.fromisocalendar(year, week, day)`, and most of the above |
| `time(hour=0, minute=0, second=0, microsecond=0, tzinfo=None)` | a time of the day |
| `timedelta(days=0, seconds=0, microseconds=0, milliseconds=0, minutes=0, hours=0, weeks=0)` | a duration: `.days`, `.seconds`, `.microseconds`, `.total_seconds()`. The difference between two dates is a duration, and it accepts `+ - * /` |
| `timezone(offset)`, `UTC` | a time zone with a fixed offset, and universal time (`timezone.utc`) |
| `tzinfo` | the type of a time zone |
| `IsoDate` | the result of `isocalendar()`: `.year`, `.week`, `.weekday` |
| `MINYEAR`, `MAXYEAR` | 1 and 9999 |
| `.dst(dt: datetime? = None) -> timedelta?` | of `tzinfo` |

```python
from datetime import datetime, date, timedelta, timezone
d = datetime.strptime("2024-02-28 23:30", "%Y-%m-%d %H:%M") + timedelta(hours=1)
print(d, d.strftime("%d/%m/%Y"), d.weekday())
print((date(2025, 1, 1) - date(2024, 1, 1)).days, date(2024, 2, 29).replace(day=1), datetime.now() > d)
baghdad = timezone(timedelta(hours=3))
print(datetime(2024, 1, 1, 12, tzinfo=baghdad).astimezone(timezone.utc))
```
```text
2024-02-29 00:30:00 29/02/2024 3
366 2024-02-01 True
2024-01-01 09:00:00+00:00
```

**Differences from Python:** Time zones are fixed offsets (no `zoneinfo`, no daylight saving time), `datetime` is not a subclass of `date`, and there is no `date.min`. Comparing a time that has a zone with one that has none
raises `TypeError`.

## `time`

The clock, waiting, and measuring time.

| Name | What it does |
|---|---|
| `time()`, `time_ns()` | the seconds (or nanoseconds) since 1970 |
| `perf_counter()`, `perf_counter_ns()`, `monotonic()`, `monotonic_ns()` | a clock that never goes back, for measuring durations |
| `sleep(seconds)` | wait |
| `strftime(format, t=None)`, `strptime(text, format)` | the current time (or t) as text, and the opposite |
| `localtime(secs=None)`, `gmtime(secs=None)`, `mktime(t)` | Unix time to its parts in local or universal time, and the opposite |
| `asctime(t=None)`, `ctime(secs=None)` | a text such as `Thu Jan  1 00:00:00 1970` |
| `struct_time` | the parts: `tm_year`, `tm_mon`, `tm_mday`, `tm_hour`, `tm_min`, `tm_sec`, `tm_wday` (Monday is 0), `tm_yday`, `tm_isdst`, `tm_gmtoff` (seconds east of UTC), `tm_zone` (its name, `None` for a time that nobody has given a zone) |
| `timezone`, `altzone`, `tzname` | seconds that the local time is behind UTC, without and with summer time, and the two names of the zone |
| `daylight` | does the time zone have summer time? |
| `process_time_ns() -> int`, `thread_time() -> float`, `thread_time_ns() -> int` | the same in nanoseconds, and for this thread |
| `process_time() -> float` | processor time of this program on all cores, without the time that it slept |
| `.tm_gmtoff` | of `struct_time` |

```python
import time
start = time.perf_counter()
time.sleep(0.05)
print(time.perf_counter() - start >= 0.05, time.strftime("%Y-%m-%d", time.gmtime(0)))
```
```text
True 1970-01-01
```

**Differences from Python:** `tm_gmtoff` is 0, not `None`, for a time without a zone, so it can be calculated with.

## `calendar`

| Name | What it does |
|---|---|
| `month(year, month)`, `calendar(year)`, `prmonth(...)`, `prcal(year)` | the calendar as text, or printed |
| `monthrange(year, month)`, `monthcalendar(year, month)` | the first weekday and the number of days, and the weeks as lists |
| `weekday(y, m, d)`, `isleap(year)`, `leapdays(y1, y2)`, `timegm(t)` | the weekday (0 is Monday), the leap year, and the seconds from a time in UTC |
| `setfirstweekday(n)`, `firstweekday()`, `weekheader(width)` | the first day of the week, and the line with the names of the days |
| `day_name`, `day_abbr`, `month_name`, `month_abbr`, `mdays` | the names in English, and the days of every month |
| `MONDAY`, `TUESDAY`, `WEDNESDAY`, `THURSDAY`, `FRIDAY`, `SATURDAY`, `SUNDAY`, `JANUARY`, `FEBRUARY`, `EPOCH` | constants |
| `Calendar(firstweekday)` | `.monthdayscalendar(y, m)`, `.monthdays2calendar(y, m)`, `.yeardayscalendar(y, width)`, `.itermonthdays(y, m)`, `.itermonthdays2(y, m)`, `.iterweekdays()`, `.firstweekday`, `.getfirstweekday()` and `.setfirstweekday(n)` |
| `TextCalendar` | `.formatmonth(y, m)`, `.formatyear(y)`, `.formatweek(...)`, `.formatday(...)`, `.formatmonthname(...)`, `.formatweekday(...)`, `.formatweekheader(w)`, `.prmonth(y, m)` and `.pryear(y)` |
| `IllegalMonthError`, `IllegalWeekdayError` | a month or a day that does not exist |

```python
import calendar
print(calendar.month(2026, 2))
print(calendar.isleap(2024), calendar.day_name[calendar.weekday(2026, 12, 25)])
```
```text
   February 2026
Mo Tu We Th Fr Sa Su
                   1
 2  3  4  5  6  7  8
 9 10 11 12 13 14 15
16 17 18 19 20 21 22
23 24 25 26 27 28

True Friday
```

There is no `HTMLCalendar`, and the names are in English only.

## `timeit`

Measures the time of a part of a program.

| Name | What it does |
|---|---|
| `timeit(f, number=1000000)` | the time in seconds for running a function this number of times |
| `repeat(f, repeat=5, number=1000000)` | several measurements |
| `Timer(f)` | the same as an object: `.timeit(n)`, `.repeat(r, n)` and `.autorange()` |
| `default_timer()`, `default_number`, `default_repeat` | the clock and the usual values |

```python
import timeit
seconds = timeit.timeit(lambda: sum(range(100)), number=1000)
print(0 <= seconds < 5)
```
```text
True
```

**Differences from Python:** The part that is measured is a function, not the text of a program. The compiler may remove a computation whose result is not used.

## `os`

Files, folders and environment variables. Paths are in `os.path`.

| Name | What it does |
|---|---|
| `listdir(path=".")`, `scandir(path=".")` | the names of what is in the folder, or `DirEntry` objects |
| `DirEntry` | `.name`, `.path`, `.is_file(follow_symlinks=True)`, `.is_dir(follow_symlinks=True)`, `.is_symlink()`, `.is_junction()`, `.inode()`, `.stat(follow_symlinks=True)` |
| `walk(top, topdown=True, onerror=None, followlinks=False)` | goes through the folder and everything below it: (the folder, its folders, its files). It does not go into links, unless `followlinks` says so |
| `mkdir(path)`, `makedirs(path, exist_ok=False)` | make a folder, or a folder with everything above it |
| `remove(path)`, `unlink(path)`, `rmdir(path)`, `removedirs(path)` | delete a file, delete an empty folder, and delete it together with its empty parents |
| `rename(src, dst)`, `replace(src, dst)` | rename or move. `replace` replaces a file that exists; so does `rename`, except on Windows, where that is a `FileExistsError` |
| `stat(path, follow_symlinks=True)`, `lstat(path)` | information about the file, or about the link itself; the result is a `stat_result` |
| `readlink(path)`, `symlink(src, dst, target_is_directory=False)`, `link(src, dst)` | where a link leads to; makes a link to `src`; makes a second name of the same file |
| `utime(path, times=None, ns=None, follow_symlinks=True)` | sets the times of access and of change, in seconds or in nanoseconds; without them to now |
| `stat_result` | `.st_mode`, `.st_ino`, `.st_dev`, `.st_nlink`, `.st_uid`, `.st_gid`, `.st_size`, `.st_atime`, `.st_mtime`, `.st_ctime`, the same three in nanoseconds: `.st_atime_ns`, `.st_mtime_ns`, `.st_ctime_ns`; on Windows `.st_reparse_tag` for links; the module `stat` explains `.st_mode` |
| `getcwd()`, `chdir(path)` | the current folder, and changing it |
| `environ` | the environment variables, of type `Environ`: `os.environ["PATH"]`, `.get(key, default)`, `.pop(key)`, `.setdefault(key, v)`, `.keys()`, `.items()`, `.copy()` |
| `Environ` | the type of `environ` |
| `getenv(key, default=None)`, `putenv(key, value)`, `unsetenv(key)` | read, write and delete a variable |
| `system(command)` | runs a command and returns its exit code |
| `getpid()`, `cpu_count()` | the number of the process, and the number of processors (or `None`) |
| `process_cpu_count()` | the number of processors that this program is allowed to use (or `None`). The variable `CYPRA_THREADS` sets the greatest number of threads for parallel loops |
| `urandom(n)` | n random bytes that are safe for security |
| `name`, `sep`, `pathsep`, `linesep`, `devnull`, `curdir`, `pardir` | properties of the system: `name` is `"nt"` on Windows and `"posix"` elsewhere |
| `path` | the module `os.path` |
| `F_OK`, `R_OK`, `W_OK`, `X_OK` | for `access` |
| `SEEK_SET`, `SEEK_CUR`, `SEEK_END`, `EX_OK`, `altsep`, `extsep` | constants |
| `abort()` | ends the program at once |
| `chmod(path: str, mode: int)` | changes the permissions of a file |
| `error` | another name of `OSError` |
| `fsdecode(filename) -> str`, `fsencode(filename) -> list[u8]`, `getcwdb() -> list[u8]` | file names as text and as bytes |
| `get_terminal_size(fd: int = 1) -> terminal_size`, `terminal_size` | the size of the window of the command line: `columns` and `lines` |
| `terminal_size` | `.columns`, `.lines` |
| `getlogin() -> str`, `getppid() -> int` | the name of the user, and the number of the process that started this one |
| `popen(cmd: str, mode: str = "r") -> _io.StringIO` | runs a command line and gives its output as a file to read |
| `strerror(code: int) -> str` | the text for the number of an error |
| `times() -> times_result`, `times_result` | processor time and time of day in seconds |
| `times_result` | `.children_system`, `.children_user`, `.elapsed`, `.user` |
| `uname() -> uname_result`, `uname_result` | the system and the computer |
| `uname_result` | `.machine`, `.nodename`, `.release`, `.sysname`, `.version` |
| `access(path: str, mode: int) -> bool` | may the file be read, written (W_OK) or does it exist (F_OK)? |
| `close(fd: int)` | for the -1 of tempfile.mkstemp() |
| `fspath(path)` | the path of a str or pathlib.Path as str, bytes as they are |
| `renames(old: str, new: str)` | like rename(), but missing directories of the target are made and those of the source that became empty are removed |

```python
import os
os.makedirs("out/a/b", exist_ok=True)
with open(os.path.join("out", "x.txt"), "w") as f: f.write("hi")
print(sorted(os.listdir("out")), os.path.getsize("out/x.txt"), os.path.isdir("out/a"))
for top, dirs, files in os.walk("out"): print(top.replace("\\", "/"), dirs, files)
print(os.getenv("NO_SUCH"), os.environ.get("NO_SUCH", "default"))
os.remove("out/x.txt")
os.removedirs("out/a/b")
try: os.remove("missing.txt")
except FileNotFoundError as e: print(e)
```
```text
['a', 'x.txt'] 2 True
out ['a'] ['x.txt']
out/a ['b'] []
out/a/b [] []
None default
[Errno 2] No such file or directory: 'missing.txt'
```

**Differences from Python:** On Windows the errors have the numbers and texts of the C library (`[Errno 2]`), not those of Windows (`[WinError 2]`). There are no file descriptors (use `open`), and no `fork` or `exec` (use `subprocess`). A path may be a `pathlib.Path` everywhere.

## `os.path`

The names of paths. The rules are those of the system on which the program runs.

| Name | What it does |
|---|---|
| `join(path, *parts)` | joins the parts with the separator of the system |
| `split(path)`, `basename(path)`, `dirname(path)` | (the folder, the name), the name alone, and the folder alone |
| `splitext(path)` | separates the extension: `("a/b.tar", ".gz")` |
| `splitdrive(path)`, `splitroot(path)` | separates the drive, and separates the drive and the root |
| `exists(path)`, `isfile(path)`, `isdir(path)`, `samefile(a, b)` | does it exist? is it a file? a folder? the same file? |
| `getsize(path)`, `getmtime(path)` | the size, and the time of the last change |
| `abspath(path)`, `realpath(path, strict=False)`, `relpath(path, start=".")`, `isabs(path)` | the full path, the full path with all links followed, the path relative to a folder, and is it a full path? |
| `normpath(path)`, `normcase(path)` | simplifies the path, and makes capital and small letters equal on Windows |
| `commonprefix(paths)`, `commonpath(paths)` | the common beginning as text, and the common folder |
| `expanduser(path)`, `expandvars(path)` | replaces `~`, and environment variables |
| `sep`, `pathsep`, `curdir`, `pardir`, `extsep` | constants |
| `altsep`, `devnull` | constants |
| `getatime(path: str) -> float`, `getctime(path: str) -> float` | the time of the last access, and of the creation (Windows) or the last change of the file's data (elsewhere) |
| `ismount(path: str) -> bool`, `lexists(path: str) -> bool` | is it a place where a drive begins? is there something with this name, also a link that leads nowhere? |
| `islink(path: str) -> bool`, `isjunction(path: str) -> bool` | is it a symbolic link? a junction (Windows)? |

```python
from os import path
print(path.splitext("a/b.tar.gz"), path.basename("a/b.txt"), path.dirname("a/b.txt"), path.exists("no"))
print(path.join("data", "in.txt").replace("\\", "/"), path.normpath("a/./b/../c").replace("\\", "/"))
```
```text
('a/b.tar', '.gz') b.txt a False
data/in.txt a/c
```

## `stat`

What the number `st_mode` of `os.stat` says.

| Name | What it does |
|---|---|
| `S_ISDIR(mode)`, `S_ISREG(mode)`, `S_ISLNK(mode)`, `S_ISCHR(mode)`, `S_ISBLK(mode)`, `S_ISFIFO(mode)`, `S_ISSOCK(mode)` | is it a folder, a file, a link, a device, a pipe, a socket? |
| `S_IMODE(mode)`, `S_IFMT(mode)` | the permissions, and the kind |
| `S_ISDOOR(mode)`, `S_ISPORT(mode)`, `S_ISWHT(mode)` | kinds that neither Windows nor Linux has: always `False` |
| `filemode(mode)` | as `ls -l` shows it: `-rw-r--r--` |
| `S_IRUSR`, `S_IWUSR`, `S_IXUSR`, `S_IRWXU` | the owner may read, write, execute; all three |
| `S_IRGRP`, `S_IWGRP`, `S_IXGRP`, `S_IRWXG` | the same for the group |
| `S_IROTH`, `S_IWOTH`, `S_IXOTH`, `S_IRWXO` | the same for everybody else |
| `S_ISUID`, `S_ISGID`, `S_ISVTX`, `S_ENFMT`, `S_IREAD`, `S_IWRITE`, `S_IEXEC` | more bits of the permissions, and older names |
| `S_IFDIR`, `S_IFREG`, `S_IFLNK`, `S_IFCHR`, `S_IFBLK`, `S_IFIFO`, `S_IFSOCK`, `S_IFDOOR`, `S_IFPORT`, `S_IFWHT` | the kinds that `S_IFMT` gives |
| `ST_*` | the places in a tuple of Python's `os.stat`: `ST_MODE` is 0 |
| `FILE_ATTRIBUTE_*`, `IO_REPARSE_TAG_*` | numbers of Windows |

```python
import os, stat
print(stat.filemode(0o100644), stat.S_ISDIR(os.stat(".").st_mode), oct(stat.S_IMODE(0o104711)))
```
```text
-rw-r--r-- True 0o4711
```

## `sys`

The program itself, its input and its output.

| Name | What it does |
|---|---|
| `argv` | the command line arguments; the first is the name of the program |
| `exit(status=None)` | ends the program with a code, or with a text that is printed to the standard error output and the code 1 |
| `stdin` | the input: `for line in sys.stdin`, `.read()`, `.readline()`, `.readlines()` |
| `stdout`, `stderr` | the output, and the error output: `.write(text)`, `.writelines(lines)`, `.flush()` |
| `StdoutBytes` | the type of `sys.stdout.buffer`, the same output for bytes: `.write(data)`, `.flush()` |
| `Stdin`, `Stdout`, `Stderr` | the types of the three above |
| `platform`, `byteorder`, `version`, `maxsize` | the system (`win32`, `linux` or `darwin`), the order of the bytes, the version of Cypra, and the greatest `int` |
| `version_info`, `VersionInfo` | 3.12, the version of Python whose results Cypra follows |
| `VersionInfo` | `.major`, `.micro`, `.minor`, `.releaselevel`, `.serial` |
| `float_info`, `FloatInfo` | the limits of `float` |
| `FloatInfo` | `.dig`, `.epsilon`, `.mant_dig`, `.max`, `.max_10_exp`, `.max_exp`, `.min`, `.min_10_exp`, `.min_exp`, `.radix`, `.rounds` |
| `implementation`, `Implementation` | the name of the implementation |
| `Implementation` | `.cache_tag`, `.name` |
| `exception() -> Exception?`, `ExceptionType` | the exception that is being handled, and the type of its class in `exc_info` |
| `hexversion`, `api_version`, `copyright`, `prefix`, `base_prefix`, `exec_prefix`, `flags`, `ps1`, `ps2`, `dont_write_bytecode` | there so that programs run unchanged |
| `maxunicode` | the greatest code of a character |
| `getdefaultencoding() -> str`, `getfilesystemencoding() -> str` | always `"utf-8"` |
| `get_int_max_str_digits() -> int`, `set_int_max_str_digits(maxdigits: int)`, `getswitchinterval() -> float`, `setswitchinterval(interval: float)`, `setrecursionlimit(limit: int)` | accepted; what is set changes nothing |
| `intern(string: str) -> str` | returns the string itself |
| `is_finalizing() -> bool` | is the program ending? |
| `executable` | the path of this program |
| `exc_info() -> (ExceptionType, Exception, str?)` | (type, value, None) of the exception that is being handled. The type has a __name__; the value is an Exception with the same text |
| `getrecursionlimit() -> int` | the stack is 64 MB or more; what is set here changes nothing |
| `getsizeof(object, default: int = 0) -> int` | about as many bytes as the value takes without what it leads to |
| `.encoding`, `.fileno() -> int`, `.isatty() -> bool`, `.readable() -> bool`, `.reconfigure(encoding: str = "utf-8", errors: str = "strict")` | of `Stdin` |
| `.encoding`, `.fileno() -> int`, `.isatty() -> bool`, `.reconfigure(...)`, `.writable() -> bool` | of `Stdout` |
| `.encoding`, `.fileno() -> int`, `.isatty() -> bool`, `.reconfigure(...)`, `.writable() -> bool` | of `Stderr` |

```python input=hello\ncypra\n
import sys
for line in sys.stdin: sys.stdout.write(line.upper())
print(sys.argv[1:], sys.maxsize)
```
```text
HELLO
CYPRA
[] 9223372036854775807
```

**Differences from Python:** `path`, `modules`, `settrace` and `getrefcount` do not exist.

## `glob`

Finds files by a pattern. What Python has in the module `fnmatch` is here too.

| Name | What it does |
|---|---|
| `glob(pattern, root_dir="", recursive=False, include_hidden=False)` | the list of matching paths: `*` is any text, `?` one character, `[a-z]` a set, and `**` any number of folders with `recursive=True` |
| `iglob(pattern, ...)` | the same as a generator |
| `fnmatch(name, pattern)`, `fnmatchcase(name, pattern)` | does the name match the pattern? The second one always distinguishes capital and small letters |
| `filter(names, pattern)` | the matching names of a list |
| `escape(name)`, `has_magic(pattern)` | a pattern that matches exactly this name, and does the text contain wildcards? |

```python
import glob
for n in ["a.txt", "b.txt", "c.md"]:
    with open(n, "w") as f: f.write(n)
print(glob.glob("*.txt"), glob.fnmatch("notes.txt", "*.t?t"), glob.filter(["a.c", "b.h"], "*.[ch]"))
```
```text
['a.txt', 'b.txt'] True ['a.c', 'b.h']
```

**Differences from Python:** The results are in alphabetical order inside every folder.

## `shutil`

Copies, moves and deletes whole files and folders.

| Name | What it does |
|---|---|
| `copyfile(src, dst)`, `copy(src, dst)`, `copy2(src, dst)` | copy a file: only the contents, also the permissions, also the times (and on Windows the attributes and the further streams of the file). In the last two `dst` may be a folder. With `follow_symlinks=False` a link is copied as a link |
| `copytree(src, dst, symlinks=False, ignore=None, copy_function=copy2, ignore_dangling_symlinks=False, dirs_exist_ok=False)` | copies a folder with everything in it; links are copied as links with `symlinks=True`, otherwise what they lead to |
| `ignore_patterns(*patterns)` | a value for the parameter `ignore`: names that are not copied |
| `move(src, dst, copy_function=copy2)` | moves a file or a folder, also to another drive. The source is deleted only when all of it has arrived; a folder is not moved into itself |
| `rmtree(top, ignore_errors=False)` | deletes a folder with everything in it, without a recycle bin. Links in it are deleted, not what they lead to; a link as `top` is an error |
| `which(cmd, path_list=None)` | the full path of a program in `PATH`, or `None` |
| `get_terminal_size(columns=80, lines=24)` | (the columns, the lines) |
| `Error`, `SameFileError`, `SpecialFileError` | the exceptions |
| `copymode(src, dst, follow_symlinks=True)`, `copystat(src, dst, follow_symlinks=True)` | copy only the permissions; the permissions and the times |
| `terminal_size` | the result of `get_terminal_size` |
| `copyfileobj(fsrc, fdst, length: int = 65536)` | copies from one open file or stream to another |
| `disk_usage(path: str) -> _Usage` | bytes of the disk that holds the path |

```python
import os
import shutil
os.makedirs("src")
for n in ["a.txt", "b.tmp"]:
    with open(os.path.join("src", n), "w") as f: f.write(n)
shutil.copytree("src", "dst", ignore=shutil.ignore_patterns("*.tmp"))
shutil.rmtree("src")
print(os.listdir("dst"), os.path.exists("src"), shutil.which("no-such-program"))
```
```text
['a.txt'] False None
```

**Differences from Python:** `move` compares folders by what they are, not by their names. CPython copies a folder into itself and deletes it, data and all, when the target is written with other letters (Windows) or leads through a link.

## `tempfile`

Temporary files and folders that are deleted automatically.

| Name | What it does |
|---|---|
| `TemporaryDirectory(suffix="", prefix="tmp", dir=None)` | a temporary folder with `with`; the variable is the path. It has `.name` and `.cleanup()` |
| `NamedTemporaryFile(mode="w+b", suffix="", prefix="tmp", dir=None, delete=True)` | an open file that is deleted when it is closed; its path is `f.name`. With `"w+"` it takes strings, without a mode bytes |
| `mkdtemp(suffix="", prefix="tmp", dir=None)` | the path of a new folder that is not deleted automatically |
| `mkstemp(suffix="", prefix="tmp", dir=None, text=False)` | `(-1, path)` of a new empty file that is not deleted automatically |
| `gettempdir()` | the folder of the system for temporary files |
| `TemporaryFile(mode = "w+b", buffering: int = -1, encoding: str? = None, newline: str? = None, suffix: str = "", prefix: str = "tmp", dir: str? = None)` | a temporary file without a name |
| `gettempprefix() -> str` | `"tmp"` |

```python
import os
import tempfile
with tempfile.NamedTemporaryFile("w+", suffix=".txt") as f:
    f.write("hello")
    f.seek(0)
    print(f.read(), os.path.exists(f.name))
print(os.path.exists(f.name))
```
```text
hello True
False
```

**Differences from Python:** `mkstemp` gives -1 in place of an open file descriptor. Nothing is deleted when the program is killed. There is no `SpooledTemporaryFile`.

## `subprocess`

Runs other programs and reads what they print.

| Name | What it does |
|---|---|
| `run(args, input=None, capture_output=False, check=False, cwd=None, env=None, text=None, shell=False, timeout=None, stdout=None, ...)` | runs a program and waits for it. `args` is a list: the program, then its arguments |
| `shell(cmd, input=None, capture_output=True, check=False, cwd=None)` | runs a command line in the shell of the system. Never put text from a source that you do not trust into it |
| `CompletedProcess` | the result: `.returncode`, `.stdout`, `.stderr`, `.args`, `.check_returncode()` |
| `check_output(args, ...)`, `check_call(args, ...)`, `call(args, ...)` | the output alone, success or an exception, and the exit code |
| `getoutput(cmd)`, `getstatusoutput(cmd)` | the output of a shell command, and the same with its exit code |
| `CalledProcessError` | the program returned a code other than zero with `check=True`: `.returncode`, `.cmd`, `.stdout`, `.stderr` |
| `SubprocessError` | the base of the exception above |
| `PIPE`, `DEVNULL`, `STDOUT` | values for `stdin=`, `stdout=` and `stderr=`: a pipe to this program, nowhere, and the same place as the output |
| `Process` | the type that `Popen(...)` returns. `.kill()`, `.pid`, `.send_signal(sig: int)`, `.terminate()`, `.wait(timeout: float? = None) -> int`; `.communicate(input=None, timeout: float? = None) -> (str, str)`: sends the input, waits for the end and gives what the program wrote: (stdout, stderr); `.poll() -> int?`: the exit code when the program has ended, else None |
| `TimeoutExpired` | the program took longer than `timeout`. `.output` |
| `list2cmdline(seq: list[str]) -> str` | a list of arguments as one command line |
| `Popen(args, stdin=None, stdout=None, stderr=None, text=None, ...)` | a program that runs while yours goes on: `.stdin`, `.stdout`, `.stderr`, `.communicate(input)`, `.wait(timeout)`, `.poll()`, `.kill()` |
| `.output` | of `CalledProcessError` |

```python
import subprocess
r = subprocess.shell("echo hello")
print(r.returncode, r.stdout.strip())
try: subprocess.shell("exit 3", check=True)
except subprocess.CalledProcessError as e: print("failed", e.returncode)
```
```text
0 hello
failed 3
```

**Bytes or text?** As in Python the output is bytes, and text with `text=True`, `encoding="..."` or `universal_newlines=True`. What was not captured is `None`.

**Differences from Python:** Write `text=True` in the call itself, not through a variable: `Popen` refuses that, and with `run` the output is a value whose type is known only while the program runs (like `json.Value`). Text is read as UTF-8 unless you give `encoding`. `stdin`, `stdout` and `stderr` take `PIPE`, `DEVNULL`, `STDOUT` and `None`, no files.

## `signal`

Functions that run when a signal arrives from the system, such as Ctrl+C or a request to end the program.

| Name | What it does |
|---|---|
| `signal(signalnum, handler)` | calls `handler(number, frame)` when the signal arrives. `frame` is always `None`. It also accepts `SIG_IGN` (ignore) and `SIG_DFL` (the usual behaviour), and returns what was there before |
| `getsignal(signalnum)` | what will happen when this signal arrives |
| `raise_signal(signalnum)` | the program sends a signal to itself |
| `pause()` | waits until a function has run for a signal |
| `SIGINT`, `SIGTERM`, `SIGBREAK` (Windows) ... | the numbers of the signals; `Signals(number).name` is the name of one |
| `SIG_DFL`, `SIG_IGN` | the usual behaviour, and ignore |
| `SIGABRT`, `SIGALRM`, `SIGFPE`, `SIGHUP`, `SIGILL`, `SIGKILL`, `SIGPIPE`, `SIGQUIT`, `SIGSEGV`, `SIGUSR1`, `SIGUSR2` | more numbers of signals |
| `Frame` | the type of `frame`. `.f_lineno` |
| `Signals` | a signal by its number, with `name` and `value`. `.value` |
| `default_int_handler(number: int, frame: Frame?)` | the handler that raises `KeyboardInterrupt` |
| `strsignal(signalnum: int) -> str?` | the description of a signal |
| `Handler(use: int, call: fn(int, Frame?) -> None)` | what signal() gets and gives: SIG_DFL, SIG_IGN or a function |

Without a handler Ctrl+C raises the exception `KeyboardInterrupt`. The main thread responds at the next place where it waits: `time.sleep`, `input`, `join`, a queue or the network. A loop that only
computes does not look: the program ends after two seconds, or when Ctrl+C is pressed a second time. There is no `alarm()`.

```python
import signal
def stop(number, frame): print("stop", signal.Signals(number).name)
signal.signal(signal.SIGTERM, stop)
signal.raise_signal(signal.SIGTERM)
```
```text
stop SIGTERM
```

## `argparse`

Reads command line arguments, with a ready-made help message: the same calls, usage lines, help texts and error messages as in Python.

| Name | What it does |
|---|---|
| `ArgumentParser(prog="", description="", epilog="", ...)` | the parser. `.prog`, `.description`, `.epilog` and `.usage` can be changed later |
| `.add_argument("names", nargs="+", help="")`, `.add_argument("-c", "--count", type=int, default=1)`, `.add_argument("--loud", action="store_true")` | an argument. A name without a dash is required and goes by its position |
| `.parse_args(args=None)`, `.parse_known_args(args=None)`, `.parse(args)` | read from the command line or from a list; the second one also returns what it does not know (it is in `.extras`, too); the third one raises `ArgumentError` instead of ending the program |
| `.add_subparsers(dest="")`, `.add_parser(name, help="")` | subcommands with their own arguments: `sub = p.add_subparsers(dest="command")`, then `sub.add_parser("init")`; without `add_subparsers` the name of the chosen one is in `.command` |
| `.add_argument_group(title)`, `.add_mutually_exclusive_group(required=False)` | arguments that stand together in the help, and arguments of which only one may be given |
| `.set_defaults(name=value)`, `.get_default(name)` | values that no argument gives |
| `.print_help()`, `.format_help()`, `.print_usage()`, `.format_usage()`, `.error(message)`, `.exit(status=0, message=None)` | the help messages, and ending the program |
| `.add_flag(name, ...)`, `.add_count(name, ...)`, `.add_list(name, ...)` | short forms for an option without a value, one that is counted (`-vvv`), and one with several values |
| `Argument` | what `add_argument` returns: `.value` is the result with its type, `.get()` may be `None`; also `.default`, `.choices` and `.convert` |
| `ListArgument`, `Flag`, `Counter` | what `add_list`, `add_flag` and `add_count` return; the result is in `.value` |
| `Action` | the common base: `.option_strings`, `.dest`, `.nargs`, `.help`, `.metavar`, `.choices`, `.required`, `.present` (was it given?), `.title()`; the parser itself uses `.take(values)`, `.reset()`, `.put(to)`, `.default_text()`, `.type_name()` and `.usage()` |
| `ArgumentError` | an argument that is not correct |
| `ONE_OR_MORE`, `ZERO_OR_MORE`, `OPTIONAL`, `REMAINDER`, `PARSER`, `SUPPRESS` | values for `nargs=`, `default=` and `help=`: `"+"`, `"*"`, `"?"`, everything that is left, and nothing at all |
| `BooleanOptionalAction` | `action=` for a pair `--name` and `--no-name` |
| `HelpFormatter`, `RawDescriptionHelpFormatter`, `RawTextHelpFormatter`, `ArgumentDefaultsHelpFormatter`, `MetavarTypeHelpFormatter` | `formatter_class=`: how the help text is laid out |
| `ArgumentTypeError` | for functions given as type=: the message is shown as it is |
| `FileType(mode = "r", bufsize: int = -1, encoding: str? = None, errors: str? = None)` | type=argparse.FileType("w"): the value is the open file; "-" is not supported |
| `Namespace(**kwargs)` | the results: args.name, vars(args)["name"], "name" in args |
| `SubParsers` | the object that add_subparsers() returns. `.title_text` |
| `.allowed`, `.const` | of `Argument` |
| `.adds`, `.allowed` | of `ListArgument` |
| `.const` | of `Flag` |
| `.parse_intermixed_args(args: list[str]? = None) -> Namespace` | of `ArgumentParser` |

```python args=Ali,Sara,-c,2,--loud
import argparse
p = argparse.ArgumentParser("greet", description="Greets people.")
p.add_argument("names", nargs="+", help="who to greet")
p.add_argument("-c", "--count", type=int, default=1, help="repetitions")
p.add_argument("--loud", action="store_true", help="shout")
args = p.parse_args()
for n in args.names: print(("HELLO " if args.loud else "hello ") + n, args.count + 1)
p.print_usage()
```
```text
HELLO Ali 3
HELLO Sara 3
usage: greet [-h] [-c COUNT] [--loud] names [names ...]
```

**Differences from Python:** The names, `action=`, `nargs=`, `dest=` and `required=` have to be literals in the call, because they decide the types: `args.count` is an `int` here. An argument that may be missing (no default, not required) is a `json.Value`, which is `None` or becomes the `str`, `int` or `float` that is expected. There are no classes of actions of one's own, no `parents=` and no files with arguments.

## `logging`

Messages with levels, to the screen or to a file.

| Name | What it does |
|---|---|
| `basicConfig(level=WARNING, format=BASIC_FORMAT, datefmt="", filename="", filemode="a", stream="stderr", force=False)` | the quick setup |
| `debug(msg)`, `info(msg)`, `warning(msg)`, `error(msg)`, `critical(msg)`, `exception(msg, e)`, `log(level, msg)` | a message with its level |
| `DEBUG`, `INFO`, `WARNING`, `ERROR`, `CRITICAL`, `NOTSET` | the levels |
| `getLogger(name="")` | the logger of this name; `"a.b"` also sends to `"a"` |
| `Logger` | has the same functions for messages, and `.setLevel(level)`, `.addHandler(h)`, `.removeHandler(h)`, `.isEnabledFor(level)`, `.getEffectiveLevel()`, `.getChild(suffix)`, `.hasHandlers()`, `.handle(r)`, and the fields `.name`, `.level`, `.parent`, `.propagate`, `.disabled`, `.handlers` |
| `StreamHandler(...)`, `FileHandler(path, mode="a")`, `RotatingFileHandler(path, mode="a", maxBytes=0, backupCount=0)`, `ListHandler()` | where the messages go: `stderr` or `stdout` (the field `stream`), a file, files that are renewed at a certain size (`.doRollover()`), and a list `.messages` for tests |
| `Handler` | the base for writing a new destination: `.emit(record)`, `.setLevel(level)`, `.setFormatter(f)`, `.format(record)`, `.flush()`, `.close()`, and `.level` and `.formatter` |
| `Formatter(fmt="%(message)s", datefmt="")` | the form of a line: `%(asctime)s`, `%(levelname)s`, `%(name)s`, `%(message)s`... It has `.format(r)` and `.formatTime(r)` |
| `LogRecord` | one message: `.name`, `.levelno`, `.levelname`, `.message`, `.created` |
| `BASIC_FORMAT`, `getLevelName(level)`, `shutdown()` | the usual form, the name of a level, and closing all destinations |

```python
import logging
logging.basicConfig(level=logging.INFO, format="%(levelname)s %(name)s: %(message)s", stream="stdout")
log = logging.getLogger("app.db")
log.info("connected")
log.debug("not shown")
try: int("x")
except ValueError as e: log.exception("bad number", e)
```
```text
INFO app.db: connected
ERROR app.db: bad number
ValueError: invalid literal for int() with base 10: 'x'
```

**Differences from Python:** The message is one value (use an f-string), and `exception` takes the exception. The loggers belong to the main thread: pass a `Logger` to `spawn` functions.

## `net`

TCP connections: client and server. It replaces `socket` and `socketserver`.

| Name | What it does |
|---|---|
| `connect(host, port, timeout=0)` | connects to a server; `timeout` is in seconds, 0 waits without limit |
| `listen(port=0, host="127.0.0.1", backlog=128)` | opens a port. Port 0 chooses a free port, and the host `""` accepts connections from other computers |
| `Connection` | `.send(data)`, `.send_text(text)`, `.recv(n=65536)`, `.readline()`, `.read_exactly(n)`, `.read_until(end)`, `.read_all()`, `.close()`, `.closed`, `.local_port()`; and `for line in c` |
| `Listener` | `.accept()` waits for the next client, `.serve(handler)` serves every client in a thread, `.close()`, `.is_open()`, `.closed`, `.host`, `.port` |
| `TimeoutError`, `ConnectionClosed` | the time is up, and the connection was lost in the middle of reading. Both are `OSError` |
| `TLSError` | the handshake failed or the certificate of the server is not valid |
| `connect_tls(host: str, port: int = 443, timeout: float = 0, verify: bool = True) -> Connection` | connects and encrypts with TLS 1.2 or 1.3. The operating system checks the certificate (SChannel on Windows, OpenSSL elsewhere) and TLSError says what is wrong with it |
| `.at_eof() -> bool`, `.encrypted`, `.poll(timeout: float = 0) -> bool`, `.settimeout(seconds: float)`, `.shutdown()`, `.start_tls(host: str, verify: bool = True)` | of `Connection` |

```python
import net
def client(port: int) -> str:
    with net.connect("localhost", port, timeout=5) as c:
        c.send_text("hello\n")
        return c.readline()
server = net.listen()
t = spawn client(server.port)
with server.accept() as c: c.send_text(c.readline().upper())
print(t.join(), end="")
server.close()
```
```text
HELLO
```

`net.connect_tls(host, 443)` opens an encrypted connection (TLS 1.2 or 1.3), and the system checks the certificate; the error is `TLSError`. There is no encrypted server and no UDP.

## `http`

An HTTP client in the manner of the library `requests`, and a small server.

| Name | What it does |
|---|---|
| `get(url, params={}, headers={}, timeout=30, allow_redirects=True)`, `head(url, ...)`, `delete(url, ...)` | a request without content |
| `post(url, data=b"", json="", params={}, headers={}, timeout=30)`, `put(url, ...)`, `patch(url, ...)` | a request with content: bytes, a string or a dictionary (as a form), or JSON text |
| `request(method, url, ...)` | any other method |
| `Response` | the answer: `.status`, `.ok`, `.text`, `.content` (bytes), `.headers`, `.url`, `.reason`, `.history`, `.raise_for_status()`. A server makes one with `Response(status, content, content_type)` |
| `Session()` | many requests to the same server over one open connection: it has `.request(...)`, `.get(...)`, `.head(...)`, `.post(...)`, `.put(...)`, `.patch(...)`, `.delete(...)`, `.close()`, and the fields `.headers`, `.timeout`, `.max_redirects` |
| `Headers` | the headers, without a difference between capital and small letters: `h["Name"]`, `.get(name, default="")`, `.get_all(name)`, `.add(name, value)`, `.items()` |
| `HTTPError` | an error in the request, or from `raise_for_status`: `.status`, `.url`. It is an `OSError` |
| `Server(host="127.0.0.1", port=0, max_body=16777216)` | a server: `.get(pattern, handler)`, `.post(...)`, `.put(...)`, `.patch(...)`, `.delete(...)`, `.route(method, pattern, handler)`, `.serve_forever()`, `.close()`, `.url`, `.host`, `.port`, `.max_body` |
| `Request` | what arrives at the server: `.method`, `.path`, `.params` (the parts `{name}` of the path), `.query`, `.headers`, `.body`, `.text`, `.form()` |
| `Handler` | the type of a handler function: `fn(Request) -> Response` |
| `text(s, status=200)`, `html(s, status=200)`, `json(s, status=200)`, `redirect(url, status=302)` | ready-made answers for the server |
| `quote(s, safe="/")`, `unquote(s)`, `urlencode(d)`, `parse_query(s, most=0)` | encode links, and decode them; `most`: how many fields are allowed, 0 for any number |
| `parse_url(url)`, `Url` | the parts of a link: `.host`, `.port`, `.target`, `.netloc()` |
| `reason_phrase(status)` | the name of a code: 404 is `"Not Found"` |
| `RequestException` | the base of the errors of requests. `.response`: the answer that raise_for_status() complained about |
| `Writer` | sends the parts of an answer. `.is_disconnected() -> bool`: has the client closed the connection?; `.write(part)`: sends a text or bytes. Raises net.ConnectionClosed when the client has left |
| `stream(parts, content_type: str = "text/plain; charset=utf-8", status: int = 200, headers: dict[str, str] = {}) -> Response` | an answer that leaves in parts, each part at once (Transfer-Encoding: chunked) |
| `.update(d: dict[str, str])` | of `Headers` |
| `.tls` | of `Url` |
| `.iter_content(chunk_size: int? = 1) -> Iterator[list[u8]]`, `.iter_lines(chunk_size: int = 512, decode_unicode=None)`, `.status_code` | of `Response` |
| `.verify` | of `Session` |
| `.is_disconnected() -> bool` | of `Request` |
| `.on_error(handler)` | of `Server` |

```python
import http
app = http.Server()                             # a free port; for real use: http.Server(port=8000)
app.get("/users/{id}", lambda req: http.text(f"user {req.params['id']} {req.query}"))
def serve(app: http.Server): app.serve_forever()
task = spawn serve(app)

r = http.get(app.url + "/users/7", params={"q": "tea & milk"}, timeout=5)
print(r.status, r.headers["Content-Type"], r.text)
print(http.get(app.url + "/nope", timeout=5).status)
app.close()
task.join()
```
```text
200 text/plain; charset=utf-8 user 7 {'q': 'tea & milk'}
404
```

Links with `https` work on the side of the client; the server speaks `http` only. The library `requests` offers the same names as in Python: `requests.get(url).json()`. A few threads serve all the clients: as many as there are processors, and more when handlers wait for something. A client who is silent has no thread and takes only a few kilobytes. Every connection has its own copy of the captured variables, so handler functions do not share data that changes; send it through a `Channel` to a thread that owns it. When a handler changes such a variable, the program says so once when the server starts, on standard error (`CYPRA_NOTES=off` turns it off). Keeping those copies apart costs time after every request, more the more the handlers hold; when the compiler can prove that no handler changes anything, it costs nothing, and `cypra check --explain` says which function stands in the way.
What the server does against attacks:

- It refuses a request that another server in front of it could understand differently (request smuggling): two lengths, a length together with chunks, names of headers with other characters than the standard allows, more than one `Host`, chunks whose lines do not end as they should. The answer is 400, and the connection ends.
- Nothing that a visitor sends becomes a line of its own in the head of an answer or in the log.
- Nobody who sends or reads slowly keeps a thread. The head of a request has to be there within `timeout` seconds, however often a letter comes; a body and an answer have to go on, with 500 bytes a second on average. On Windows and macOS a client who reads slowly does keep a thread, up to `timeout` seconds without progress.
- There are limits: 16 KB for the first line, 64 KB and 200 lines for the headers, `max_body` for the body, 10,000 fields for `form()`, a quarter of the memory for everything that waits to be sent or received, and another quarter for the threads whose handlers wait for something. When the files that the system allows run out, the connection that has been silent for the longest time is closed.
- A visitor sees status 500 when a handler raises, not the error; that stands in the log.

It cannot know who may see or change what: that, tokens against forged forms, and limits for each visitor are the work of the program. It speaks no `https`, so put a proxy in front of it that does. The proxy may also limit how many requests come from one address.

## `PIL`

The package Pillow: `from PIL import Image`. Examples are in [PIL.md](games/PIL.md).

## `PIL.Image`

Pictures, with the names of Python's Pillow: opening, saving (PNG and BMP), resizing, cutting, pasting, converting. Examples are in [PIL.md](games/PIL.md).

| Name | What it does |
|---|---|
| `AFFINE` | for `transform`; the other names are those of Pillow, see [PIL.md](games/PIL.md) |

**Differences from Python:** a pixel can be taken for a number and for a tuple, whatever the mode; open() also takes the contents of a file as bytes, and im.encoded("PNG") gives them (there is no BytesIO); im.palette is a list of bytes; getextrema() is a list; no JPEG, GIF or TIFF, no drawing (pygame.draw), no filters.

## `asyncio`

Many tasks that wait at the same time, like Python's asyncio.

| Name | What it does |
|---|---|
| `Future` | a result that comes later. `.add_done_callback(fn: fn(Future[T]) -> None)`, `.cancelled() -> bool`, `.done() -> bool`, `.exception() -> BaseException?`, `.get_name() -> str`, `.result() -> T`, `.set_exception(exception: BaseException)`, `.set_name(value: str)`, `.set_result(result: T)`; `.cancel(msg: str? = None) -> bool`: A task raises CancelledError where it waits |
| `Runner` | runs several coroutines in one event loop. `.close()`, `.run(coro)` |
| `sleep(delay: float, result=...)` | waits without holding up the other tasks |
| `shield(arg)` | protects a task from being cancelled from outside |
| `current_task(loop=None) -> _TaskInfo?`, `all_tasks(loop=None) -> list[_TaskInfo]` | the running task, and all tasks that have not ended |
| `iscoroutine(obj) -> bool` | is it a coroutine? |
| `Queue(maxsize: int = 0)`, `PriorityQueue(maxsize: int = 0)`, `LifoQueue(maxsize: int = 0)` | queues between tasks: first in first out, smallest first, last in first out |
| `Queue` | `.empty() -> bool`, `.full() -> bool`, `.get() -> T`, `.get_nowait() -> T`, `.join()`, `.maxsize`, `.put(item: T)`, `.put_nowait(item: T)`, `.qsize() -> int`, `.task_done()` |
| `Lock`, `Semaphore(value: int = 1)`, `BoundedSemaphore(value: int = 1)`, `Event`, `Condition()` | tasks that wait for each other |
| `Lock` | `.acquire() -> bool`, `.locked() -> bool`, `.release()` |
| `Semaphore` | `.acquire() -> bool`, `.locked() -> bool`, `.release()` |
| `Event` | `.clear()`, `.is_set() -> bool`, `.set()`, `.wait() -> bool` |
| `Condition` | `.acquire() -> bool`, `.notify(n: int = 1)`, `.notify_all()`, `.release()`, `.wait() -> bool`, `.wait_for(predicate: fn() -> bool) -> bool` |
| `QueueEmpty`, `QueueFull` | raised by `get_nowait` and `put_nowait` |
| `CancelledError`, `TimeoutError`, `InvalidStateError`, `IncompleteReadError` | the exceptions |
| `IncompleteReadError` | `.expected`, `.partial` |
| `FIRST_COMPLETED`, `FIRST_EXCEPTION`, `ALL_COMPLETED` | when `wait` returns |
| `get_event_loop() -> _Loop`, `get_running_loop() -> _Loop`, `new_event_loop() -> _Loop`, `set_event_loop(loop)` | the event loop itself; most programs need only `run` |
| `StreamReader`, `StreamWriter`, `open_connection(host: str, port: int, ssl: bool? = None) -> (StreamReader, StreamWriter)`, `Server` | TCP connections, as client and as server |
| `StreamReader` | `.at_eof() -> bool`, `.readexactly(n: int) -> list[u8]`, `.readline() -> list[u8]`, `.readuntil(separator: list[u8] = b"\n") -> list[u8]`; `.read(n: int = -1) -> list[u8]`: up to n bytes, or everything up to the end of the connection |
| `StreamWriter` | `.close()`, `.drain()`, `.get_extra_info(name: str, default=None) -> (str, int)`, `.is_closing() -> bool`, `.wait_closed()`, `.write(data: list[u8])`, `.write_eof()`, `.writelines(data: list[list[u8]])` |
| `Server` | `.close()`, `.is_serving() -> bool`, `.port`, `.serve_forever()`, `.sockets`, `.wait_closed()` |
| `create_task(coro, name: str? = None, context=None)` | starts a coroutine as a task that runs when the caller waits for something |
| `ensure_future(coro_or_future)` | A task for anything that can be awaited |
| `run(main, debug: bool? = None, loop_factory=None)` | runs the coroutine until it ends; tasks that are left then are cancelled |
| `gather(*aws, return_exceptions = False)` | all results, in the order of the arguments. The first exception is raised at once; the other tasks go on |
| `wait_for(fut, timeout: float?)` | the result, or TimeoutError after so many seconds; the task is cancelled then |
| `wait(aws, timeout: float? = None, return_when: str = "ALL_COMPLETED")` | (done, pending) |
| `as_completed(aws, timeout: float? = None)` | awaitables that give the results in the order in which they come |
| `to_thread(func, *args, **kwargs)` | runs an ordinary function; the others wait while it calculates, but not while it waits itself |
| `timeout` | `async with asyncio.timeout(2):` raises `TimeoutError` when the block takes longer. `.delay`, `.expired() -> bool` |
| `TaskGroup` | async with asyncio.TaskGroup() as tg: tg.create_task(f()): waits for all of them at the end; when one fails, the others are cancelled. `.create_task(coro, name: str? = None)` |
| `start_server(client_connected_cb, host: str? = None, port: int = 0) -> Server` | calls client_connected_cb(reader, writer) as a task for every connection |

**Differences from Python:** gather() of different types gives a tuple, not a list; return_exceptions=True needs the same type for all and gives (value, None) or (None, exception) for each. The event loop has only a few methods; there are no subprocesses, signals, transports and protocols.

## `atexit`

Functions that run when the program ends, like Python's atexit.

| Name | What it does |
|---|---|
| `register(func, *args, **kwargs)` | a function to run when the program ends; the last one runs first |

## `bits`

Numbers and their bit patterns, for binary file formats and fast kernels.

| Name | What it does |
|---|---|
| `f32_from(b: u32) -> f32`, `f64_from(b: int) -> float`, `f32_bits(x: f32) -> u32`, `f64_bits(x: float) -> int`, `f16_from(b: u16) -> f32`, `bf16_from(b: u16) -> f32` | the bits of a float as an integer, and back |
| `u16_at(b: list[u8], i: int) -> u16`, `i16_at(b: list[u8], i: int) -> int`, `u32_at(b: list[u8], i: int) -> u32`, `i32_at(b: list[u8], i: int) -> int`, `u64_at(b: list[u8], i: int) -> u64`, `int_at(b: list[u8], i: int) -> int`, `f32_at(b: list[u8], i: int) -> f32`, `f64_at(b: list[u8], i: int) -> float` | read a number at a place in a list of bytes |
| `set_u16(b: list[u8], i: int, x: u16) -> None`, `set_u32(b: list[u8], i: int, x: u32) -> None`, `set_i32(b: list[u8], i: int, x: i32) -> None`, `set_u64(b: list[u8], i: int, x: u64) -> None`, `set_f32(b: list[u8], i: int, x: f32) -> None`, `set_f64(b: list[u8], i: int, x: float) -> None` | write a number at a place in a list of bytes |
| `append_u16(b: list[u8], x: u16) -> None`, `append_i16(b: list[u8], x: i16) -> None`, `append_u32(b: list[u8], x: u32) -> None`, `append_i32(b: list[u8], x: i32) -> None`, `append_u64(b: list[u8], x: u64) -> None`, `append_f32(b: list[u8], x: f32) -> None`, `append_f64(b: list[u8], x: float) -> None` | append a number to a list of bytes |
| `lowest(x: u64) -> int`, `highest(x: u64) -> int`, `swap_bytes(x: u64) -> u64`, `mul_high(a: u64, b: u64) -> u64` | the number of the lowest and of the highest bit that is set, the bytes in reverse order, and the upper half of a product |
| `Block`, `block_at(b: list[u8], i: int) -> Block`, `set_block(b: list[u8], i: int, x: Block) -> None`, `block_u32(a: u32, b: u32, c: u32, d: u32) -> Block` | 16 bytes as one value: read, write, build from four numbers |
| `Block` | `.hi`, `.lo` |
| `add_u16(a: Block, b: Block) -> Block`, `add_u32(a: Block, b: Block) -> Block`, `add_u64(a: Block, b: Block) -> Block`, `low_bytes(a: Block) -> Block`, `high_bytes(a: Block) -> Block`, `sum_bytes(a: Block) -> Block`, `shift_u32(a: Block, n: int) -> Block`, `shift_u64(a: Block, n: int) -> Block`, `turn_u32(a: Block, n: int) -> Block`, `turn_u64(a: Block, n: int) -> Block`, `next_u32(a: Block, b: Block) -> Block`, `swap_u32(a: Block) -> Block`, `swap_u64(a: Block) -> Block`, `swap_block(a: Block) -> Block` | arithmetic on the numbers inside of a block |
| `has_clmul() -> bool`, `clmul_low(a: Block, b: Block) -> Block`, `clmul_high(a: Block, b: Block) -> Block` | multiplication without carry, for checksums; does the processor have it? |
| `has_sha() -> bool`, `sha256_rounds(x: Block, y: Block, w: Block) -> (Block, Block)`, `sha256_words(a: Block, b: Block, c: Block, d: Block) -> Block`, `sha1_rounds(s: Block, w: Block, kind: int) -> Block`, `sha1_e(before: Block, w: Block) -> Block`, `sha1_words(a: Block, b: Block, c: Block, d: Block) -> Block` | the SHA instructions of the processor |

## `cmath`

Functions for complex numbers, calculated as in CPython (cmathmodule.c), so that the last digit is the same. The way of each one avoids that something overflows or loses its digits on the way. inf and nan as arguments: only phase, polar, isclose and the tests have CPython's special answers; the others give what the formula gives.

| Name | What it does |
|---|---|
| `pi`, `e`, `tau`, `inf`, `nan`, `infj`, `nanj` | constants; the last two are the imaginary infinity and the imaginary "not a number" |
| `phase(x) -> float`, `polar(x) -> tuple[float, float]`, `rect(r: float, phi: float) -> complex` | the angle; length and angle together; and the number for a length and an angle |
| `exp(x) -> complex`, `log(x, base=None) -> complex`, `log10(x) -> complex`, `sqrt(x) -> complex` | powers, logarithms and the square root |
| `sin(x) -> complex`, `cos(x) -> complex`, `tan(x) -> complex`, `asin(x) -> complex`, `acos(x) -> complex`, `atan(x) -> complex` | the trigonometric functions and their inverses |
| `sinh(x) -> complex`, `cosh(x) -> complex`, `tanh(x) -> complex`, `asinh(x) -> complex`, `acosh(x) -> complex`, `atanh(x) -> complex` | the hyperbolic functions and their inverses |
| `isfinite(x) -> bool`, `isinf(x) -> bool`, `isnan(x) -> bool`, `isclose(a, b, rel_tol: float = 1e-09, abs_tol: float = 0.0) -> bool` | questions about a number |

## `concurrent.futures`

Functions that run at the same time and give their results later, like Python's concurrent.futures.

| Name | What it does |
|---|---|
| `ThreadPoolExecutor(max_workers: int? = None, thread_name_prefix: str = "", initializer: (fn() -> None)? = None)` | threads that take turns, for waiting: `submit(f, x)` gives a `Future`, `map(f, xs)` the results in order. `.shutdown(wait: bool = True, cancel_futures: bool = False)`, `.submit(fn, *args, **kwargs)`; `.map(fn, a, b=..., c=..., timeout: float? = None, chunksize: int = 1)`: f(x) for every x, or f(x, y) for the elements of two iterables; the results in this order |
| `ProcessPoolExecutor(...)`, `ProcessFuture` | the same on all cores, for calculations; arguments and results are copied |
| `ProcessPoolExecutor` | `.map(fn, a, b=..., timeout: float? = None, chunksize: int = 1)`, `.shutdown(wait: bool = True, cancel_futures: bool = False)`, `.submit(fn, *args)` |
| `ProcessFuture` | `.add_done_callback(fn: fn(ProcessFuture[T]) -> None)`, `.cancel() -> bool`, `.cancelled() -> bool`, `.done() -> bool`, `.exception(timeout: float? = None) -> Exception?`, `.result(timeout: float? = None) -> T`, `.running() -> bool` |
| `Executor` | what the executors have in common. `.shutdown(wait: bool = True, cancel_futures: bool = False)` |
| `Future` | a result that comes later. `.add_done_callback(fn: fn(Future[T]) -> None)`, `.cancelled() -> bool`, `.done() -> bool`, `.exception(timeout: float? = None) -> Exception?`, `.result(timeout: float? = None) -> T`, `.running() -> bool`, `.set_exception(exception: Exception)`, `.set_result(result: T)`, `.set_running_or_notify_cancel() -> bool`; `.cancel() -> bool`: works as long as the function has not started |
| `DoneAndNotDoneFutures` | the result of `wait`: `done` and `not_done`. `.done`, `.not_done` |
| `FIRST_COMPLETED`, `FIRST_EXCEPTION`, `ALL_COMPLETED` | when `wait` returns |
| `Error`, `CancelledError`, `InvalidStateError`, `BrokenExecutor`, `TimeoutError` | the exceptions |
| `as_completed(fs, timeout: float? = None)` | the futures in the order in which they finish |
| `wait(fs, timeout: float? = None, return_when: str = "ALL_COMPLETED")` | two lists: those that are done and the others |

## `doctest`

Cypra does not run the examples in the texts of functions yet. A program that calls testmod() works as before and is told so once.

| Name | What it does |
|---|---|
| `testmod(m=None, name=None, globs=None, verbose=None, report=True, optionflags=0, raise_on_error=False, exclude_empty=False) -> TestResults` | does not run the examples yet, and says so once |
| `TestResults` | the result of `testmod`. `.attempted`, `.failed` |
| `ELLIPSIS`, `NORMALIZE_WHITESPACE`, `IGNORE_EXCEPTION_DETAIL`, `SKIP` | options, accepted so that programs run unchanged |

## `errno`

The numbers of system errors, like Python's errno: compare e.errno of an OSError with them.

| Name | What it does |
|---|---|
| `EPERM`, `ENOENT`, `EINTR`, `EIO`, `ENOEXEC`, `EBADF`, `ECHILD`, `EAGAIN`, `EWOULDBLOCK`, `ENOMEM`, `EACCES`, `EFAULT`, `EBUSY`, `EEXIST`, `EXDEV`, `ENODEV`, `ENOTDIR`, `EISDIR`, `EINVAL`, `EMFILE`, `EFBIG`, `ENOSPC`, `ESPIPE`, `EROFS`, `EPIPE`, `EDOM`, `ERANGE`, `ENAMETOOLONG`, `ENOTEMPTY`, `EADDRINUSE`, `EADDRNOTAVAIL`, `ENETUNREACH`, `ECONNABORTED`, `ECONNRESET`, `ENOTCONN`, `ETIMEDOUT`, `ECONNREFUSED`, `EHOSTUNREACH` | the numbers of the errors, as in `OSError.errno` |
| `errorcode` | from the number to the name |

## `gc`

The garbage collector, like Python's gc. It runs by itself; there is no reference counting, so enable() and disable() change nothing.

| Name | What it does |
|---|---|
| `collect(generation: int = 2) -> int` | collects the memory that nothing refers to any more |
| `enable()`, `disable()`, `isenabled() -> bool` | remember the setting; the collector runs by itself in any case |
| `freeze()`, `unfreeze()`, `get_threshold() -> (int, int, int)`, `set_threshold(threshold0: int, threshold1: int = 10, threshold2: int = 10)`, `get_count() -> (int, int, int)` | accepted so that programs run unchanged |

## `getpass`

The name of the user, and passwords typed without showing them, like Python's getpass.

| Name | What it does |
|---|---|
| `getpass(prompt: str = "Password: ", stream=None) -> str` | asks for a password without showing what is typed |
| `getuser() -> str` | the name of the user |
| `GetPassWarning` | the warning when the typing cannot be hidden |

## `gl2d`

Text, boxes and pictures over a scene of moderngl: scores, menus, inventories. Everything between begin() and end() needs a few draws in all. Examples are in [gl2d.md](games/gl2d.md).

| Name | What it does |
|---|---|
| `Canvas(ctx: moderngl.Context, font: str = "segoeui")` | collects what is drawn between `begin` and `end`. `.end()`; `.begin(size: (int, int))`: size: of the target in pixels; the origin is its left upper corner; `.font`: used when text() names none; `.image(texture: moderngl.Texture, rect, area=None, color="white", radius: float = 0.0)`: A texture, or its part `area` in pixels, in a rectangle. The first row of the texture is at the top; `.rect(rect, color, radius: float = 0.0, border: float = 0.0)`: A box with round corners; border > 0 draws only its edge; `.text(...)`: one or more lines. align: which side of the text is at pos: "left", "center" or "right"; `.text_size(text: str, size: int = 20, font: str = "") -> (int, int)`: what text() would need |

## `glm`

Vectors, matrices and quaternions for graphics, with the names of GLM (C++) and PyGLM (Python). Written in Cypra. Examples are in [glm.md](games/glm.md).

| Name | What it does |
|---|---|
| `dot(a, b)`, `cross(a, b)`, `length2(v)`, `length(v)`, `distance2(a, b)`, `distance(a, b)`, `normalize(v)`, `reflect(i, n)`, `faceforward(n, i, nref)` | vectors: products, lengths, distances, directions |
| `mat3(a=None, b=None, c=None, d=None, e=None, f=None, g=None, h=None, i=None)`, `mat4`, `transpose(m)`, `determinant(m) -> f32`, `inverse(m)`, `row(m, i: int, v=None)` | matrices |
| `mat3` | `.c0`, `.c1`, `.c2`, `.to_bytes() -> bytes`, `.to_list() -> list[list[f32]]` |
| `mat4` | `.c0`, `.c1`, `.c2`, `.c3`, `.to_bytes() -> bytes`, `.to_list() -> list[list[f32]]` |
| `translate(m, v=None) -> mat4`, `scale(m, v=None) -> mat4`, `rotate(m, angle, axis=None)` | move, stretch and turn a matrix |
| `lookAt(eye, center, up) -> mat4`, `lookAtRH(eye, center, up) -> mat4`, `lookAtLH(eye, center, up) -> mat4` | the camera |
| `perspectiveNO(fovy: float, aspect: float, near: float, far: float) -> mat4`, `perspectiveFov(fov: float, width: float, height: float, near: float, far: float) -> mat4`, `infinitePerspective(fovy: float, aspect: float, near: float) -> mat4`, `frustum(...)` | projections with perspective |
| `ortho(...)`, `orthoNO(...)`, `orthoZO(...)` | projections without perspective |
| `unProject(win, model: mat4, proj: mat4, viewport) -> vec3`, `pickMatrix(center, delta, viewport) -> mat4` | from the screen back to the scene |
| `quat(w=None, x=None, y=None, z=None)`, `quat_cast(m) -> quat`, `mat3_cast(q: quat) -> mat3`, `mat4_cast(q: quat) -> mat4`, `angle(q: quat) -> f32`, `axis(q: quat) -> vec3`, `conjugate(q: quat) -> quat`, `pitch(q: quat) -> f32`, `yaw(q: quat) -> f32`, `roll(q: quat) -> f32`, `quatLookAt(direction: vec3, up: vec3) -> quat` | turns as quaternions |
| `quat` | `.to_bytes() -> bytes`, `.to_list() -> list[f32]`, `.to_tuple() -> (f32, f32, f32, f32)`, `.w`, `.x`, `.y`, `.z` |
| `packSnorm4x8(v: vec4) -> int`, `unpackUnorm4x8(p: int) -> vec4`, `unpackSnorm4x8(p: int) -> vec4`, `packUnorm2x16(v: vec2) -> int`, `packSnorm2x16(v: vec2) -> int`, `unpackUnorm2x16(p: int) -> vec2`, `unpackSnorm2x16(p: int) -> vec2` | several small numbers in one integer, as shaders do it |
| `normalize_all(vectors: list[vec3], out: list[vec3]? = None) -> list[vec3]`, `multiply_all(m: mat4, matrices: list[mat4], out: list[mat4]? = None) -> list[mat4]` | the same for whole lists |
| `pi() -> float`, `two_pi() -> float`, `half_pi() -> float`, `quarter_pi() -> float`, `one_over_pi() -> float`, `root_two() -> float`, `root_three() -> float`, `golden_ratio() -> float`, `e() -> float` | constants, called as functions |
| `refract(i, n, eta)` | eta: the refractive index outside divided by the one inside; the zero vector when all light is reflected |
| `mat2(a=None, b=None, c=None, d=None)` | the columns are c0, c1 ...; mat4() is the unit matrix, mat4(2) has 2 on the diagonal. `.c0`, `.c1`, `.to_bytes() -> bytes`, `.to_list() -> list[list[f32]]` |
| `inverseTranspose(m)` | for normals: transpose(inverse(m)) |
| `affineInverse(m: mat4) -> mat4` | the inverse of a matrix that turns, scales and moves (its last row is 0 0 0 1); faster |
| `matrixCompMult(a, b)` | element by element |
| `outerProduct(a, b)` | the matrix whose element [c, r] is a[r] * b[c] |
| `column(m, i: int, v=None)` | column(m, i) is m[i], column(m, i, v) is m with another one; row works in the same way |
| `perspective(fovy: float, aspect: float, near: float, far: float) -> mat4` | fovy: the whole vertical angle; aspect: width / height |
| `perspectiveZO(fovy: float, aspect: float, near: float, far: float) -> mat4` | depth from 0 (near) to 1 (far). With near and far exchanged from 1 to 0, which is much more exact for things far away |
| `project(obj, model: mat4, proj: mat4, viewport) -> vec3` | from the world to the window and back; viewport is (x, y, width, height), the depth in the window goes from 0 to 1 |
| `angleAxis(angle, axis) -> quat` | the turn by `angle` around the axis, a vector of length 1 |
| `slerp(a: quat, b: quat, t) -> quat` | the way from a to b at constant speed, on the shorter side |
| `eulerAngles(q: quat) -> vec3` | angles around x, y and z: quat(eulerAngles(q)) is q again |
| `rotation(a: vec3, b: vec3) -> quat` | the shortest turn that brings the direction a to the direction b; both of length 1 |
| `packUnorm4x8(v: vec4) -> int` | the bytes of a u8vec4 (or i8vec4) with x in the lowest one; 1.0 is 255 (127) |
| `packSnorm3x10_1x2(v: vec4) -> int` | three numbers of 10 bits and one of 2: the attribute type GL_INT_2_10_10_10_REV |
| `transform_points(m: mat4, points: list[vec3], out: list[vec3]? = None) -> list[vec3]` | (m * vec4(p, 1)).xyz for every point: for matrices that move, turn and scale |
| `transform_directions(m: mat4, directions: list[vec3], out: list[vec3]? = None) -> list[vec3]` | (m * vec4(v, 0)).xyz: directions, which are not moved |
| `project_points(m: mat4, points: list[vec3], out: list[vec3]? = None) -> list[vec3]` | the same divided by the fourth number: from the world to the screen |
| `value_ptr(v)` | all components one after another, for uniforms: list[f32] for the types without a letter in front |
| `epsilon() -> float` | of f32 |

**Differences from Python:** What gives nan there raises an exception: ZeroDivisionError for normalize(vec3(0)), and for the inverse of a singular matrix. `/` on integer vectors cuts the fraction off as in C, `//` and `%` round down as in Python: -1 // 16 is -1, the way to find a chunk. m[3][0] = 5 would change a copy of the column: write m[3, 0] = 5. Of the swizzles only the usual ones exist, and only for reading. There are no matrices that are not square, no arrays (use lists) and no references.

## `gpu`

The graphics card as a calculator, and the language on it. Examples are in [gpu.md](games/gpu.md).

| Name | What it does |
|---|---|
| `Array2`, `Array3`, `Texture3D` | arrays with two and three dimensions, and a texture with depth |
| `Texture3D` | `.fetch(x: int, y: int, z: int, lod: int = 0) -> vec4`, `.sample(at) -> vec4`, `.sample_lod(at, lod: f32) -> vec4`, `.size(lod: int = 0) -> (int, int, int)` |
| `empty(shape, dtype=f32)`, `ones(shape, dtype=f32)`, `zeros_like(a: ndarray[T, S]) -> ndarray[T, S]`, `arange(start: int, stop: int? = None, step: int = 1, dtype=i32)`, `asarray(xs, dtype=None)` | make arrays on the graphics card |
| `sin(x)`, `cos(x)`, `tan(x)`, `asin(x)`, `acos(x)`, `atan(x)`, `exp(x)`, `log(x)`, `log2(x)`, `tanh(x)`, `sqrt(x)`, `floor(x)`, `atan2(y, x)`, `pow(x, y)` | functions on the numbers of a shader or an array |
| `instance_id() -> int`, `draw_id() -> int`, `front_facing() -> bool`, `dfdy(x: f32) -> f32`, `fwidth(x: f32) -> f32` | values that a shader is given |
| `available() -> bool` | is there a graphics card that can calculate, and is it switched on? |
| `name() -> str` | its name, for example "AMD Radeon(TM) 890M Graphics"; "" without one |
| `reason() -> str` | why it cannot be used |
| `use(on: bool) -> bool` | gpu.use(False): @gpu functions run on the processor from now on, for example to compare or to find a mistake. Returns the old setting |
| `sync()` | waits until the card has finished everything, and raises what went wrong there |
| `processor() -> str` | what the running program knows of the processor; "" when the runtime does not tell |
| `describe() -> str` | what was recognised, in one line; what the numbers mean stands in gpucard.h |
| `ndarray` | memory of the graphics card that ordinary code can use like a list. T: numbers, or structs of numbers. S: the type of the shape. `.copy() -> ndarray[T, S]`, `.fill(v: T)`, `.itemsize`, `.max() -> T`, `.mean() -> float`, `.min() -> T`, `.nbytes`, `.ndim`, `.shape`, `.size`, `.sum()`, `.tolist()`; `.bind(slot: int)`: makes it the storage buffer with this number; `.glo`: the number of the buffer in OpenGL, for drawing with it: ctx.external_buffer(a.glo); `.ravel() -> list[T]`: all elements in one list, whatever the shape is; `.read_into(xs: list[T])`: all elements into a list of the same length that is there already: the quickest way back; `.reshape(shape)`: the same memory with another shape; `.set(xs: list[T])`: replaces the elements by those of a list |
| `Array` | names for annotations: gpu.Array[f32] has one dimension, gpu.Array2[f32] two |
| `zeros(shape, dtype=f32)` | gpu.zeros(10), gpu.zeros((480, 640), u32): f32 is the default type, because the card is made for it |
| `full(shape, value)` | the type of the array is the one of the value: gpu.full(100, f32(0.5)), gpu.full(100, Particle(...)) |
| `array(xs, dtype=None)` | from a list of numbers or structs, a list of rows, or a numpy array. With a type the numbers are converted: gpu.array(xs, f32) |
| `map(f, a)` | gpu.map(f, a): a new array with f(x) for every element x of a. f is any function that can run on the card, also a lambda |
| `map2(f, a, b)` | gpu.map2(f, a, b): the same with two arrays of one shape |
| `dot(a, b)` | products: of two rows of numbers (a number), of matrices, of a matrix and a row. a @ b is the same |
| `cumsum(a: ndarray[T, (int,)]) -> ndarray[T, (int,)]` | the sums of the first 1, 2, 3 ... elements |
| `fetch_add(a, i: int, v)` | adds v to a[i] in one step, whatever the other iterations do at that moment, and returns the number that stood there before |
| `Random(seed: int, i: int = 0)` | random numbers for one iteration: the numbers depend only on the seed and the number that are given, so the card and the processor make the same ones, in any order. `.random() -> f32`, `.uniform(low: f32 = 0.0, high: f32 = 1.0) -> f32`; `.bits() -> u32`: 32 random bits; `.integers(low: int, high: int? = None) -> int`: low <= x < high; with one argument 0 <= x < low; `.normal(loc: f32 = 0.0, scale: f32 = 1.0) -> f32`: normal distribution (Box and Muller) |
| `glsl(f) -> str` | the text of such a function in the shading language GLSL, for ctx.program(vertex_shader=..., fragment_shader=...) |
| `program(ctx, vertex, fragment)` | both functions as a program of moderngl. The compiler makes sure that they fit together |
| `layout(xs) -> (str, str)` | how the structs of a list lie in a buffer: the format and the names, as in ctx.vertex_array(prog, [(buffer, *gpu.layout(xs))]) |
| `mesh(ctx, prog, corners, index=None)` | A vertex array of moderngl whose corners are the structs of a list or array. index: which corners make up the triangles, a list of u32 or u16 |
| `vertex_id() -> int` | in @vertex functions: the number of the corner, of the instance, and of the drawing command |
| `discard()` | in @fragment functions: leaves the pixel as it is, and ends the function |
| `pixel() -> vec2` | ... the place of the pixel, the middle of the first one is (0.5, 0.5), and whether it is the front of the triangle |
| `dfdx(x: f32) -> f32` | ... how much a value changes to the next pixel on the right, to the one above, and in both directions together |
| `Texture` | pictures as parameters of drawing functions. There they are what moderngl has bound: tex.use(0) and prog["tex"] = 0. `.height`, `.size(lod: int = 0) -> (int, int)`, `.smooth`, `.width`; `.fetch(x: int, y: int, lod: int = 0) -> vec4`: one pixel; `.sample(uv) -> vec4`: the color at a place from (0, 0) to (1, 1); outside of it the picture is repeated; `.sample_lod(uv, lod: f32) -> vec4`: from a smaller version of the picture: 0 is the original |
| `TextureArray` | many pictures of one size. `.fetch(x: int, y: int, layer: int, lod: int = 0) -> vec4`, `.layers`, `.sample(uv, layer) -> vec4`, `.sample_lod(uv, layer, lod: f32) -> vec4`, `.size(lod: int = 0) -> (int, int, int)` |
| `TextureCube` | six pictures around a point: sample(direction). `.sample(direction) -> vec4`, `.sample_lod(direction, lod: f32) -> vec4` |
| `ShadowMap` | A depth texture whose compare_func is set: how much of the light arrives, 0 to 1. `.compare(uv, depth: f32) -> f32` |

## `hints`

Hints for the processor: they change how fast a program runs, never what it computes.

| Name | What it does |
|---|---|
| `prefetch(xs, i: int) -> None` | fetches the memory of a list element early; it changes no result |

## `io`

Files in memory: StringIO for text and BytesIO for bytes, with the methods of Python's.

| Name | What it does |
|---|---|
| `StringIO(initial_value: str = "", newline: str? = "\n")` | a text file in memory. `.close()`, `.closed`, `.flush()`, `.getvalue() -> str`, `.isatty() -> bool`, `.read(size: int? = -1) -> str`, `.readable() -> bool`, `.readlines() -> list[str]`, `.seek(offset: int, whence: int = 0) -> int`, `.seekable() -> bool`, `.tell() -> int`, `.truncate(size: int? = None) -> int`, `.writable() -> bool`, `.write(s: str) -> int`, `.writelines(lines)`; `.readline(size: int = -1) -> str`: the next line with its end, "" at the end of the text |
| `BytesIO(initial_bytes: list[u8] = b"")` | a binary file in memory. `.close()`, `.closed`, `.flush()`, `.getvalue() -> list[u8]`, `.isatty() -> bool`, `.read(size: int? = -1) -> list[u8]`, `.read1(size: int? = -1) -> list[u8]`, `.readable() -> bool`, `.readinto(b: list[u8]) -> int`, `.readline(size: int = -1) -> list[u8]`, `.readlines() -> list[list[u8]]`, `.seek(offset: int, whence: int = 0) -> int`, `.seekable() -> bool`, `.tell() -> int`, `.truncate(size: int? = None) -> int`, `.writable() -> bool`, `.write(b: list[u8]) -> int`, `.writelines(lines)`; `.getbuffer() -> list[u8]`: the bytes themselves, not a copy |
| `SEEK_SET`, `SEEK_CUR`, `SEEK_END` | for `seek`: from the beginning, from here, from the end |
| `DEFAULT_BUFFER_SIZE` | 8192 |
| `UnsupportedOperation` | reading from a file that is only written, and the like |

## `llm`

Language models on the processor: loads the GGUF files of Ollama or llama.cpp and writes text with them. Everything is Cypra.

| Name | What it does |
|---|---|
| `LLM` | a model that is loaded. `.model`, `.name`, `.stats`, `.tokenizer`; `.chat(...)`: A conversation. The options are those of generate(); `.generate(...)`: continues the text and gives the new text in pieces, as it comes; `.generate_ids(ids: list[int], max_tokens: int, sampler: Sampler, stop: list[str] = []) -> Iterator[str]`: the same for a text that is tokens already; `.guess`: so many tokens are guessed ahead at most. That changes the speed, but never the text; `.tokens(prompt: list[int], max_tokens: int, sampler: Sampler) -> Iterator[int]`: the numbers of the new tokens, without the one that ends the text |
| `Chat` | a conversation that remembers what was said. `.ask(text: str) -> str`, `.llm`, `.max_tokens`, `.sampler`, `.stop`, `.think`; `.messages`: role ("system", "user" or "assistant") and text; may be changed between two questions; `.send(text: str) -> Iterator[str]`: the answer in pieces, as they come; `.thoughts`: of the last answer |
| `Stats` | what the last generate(), send() or ask() has done so far. `.load_seconds`, `.prompt_seconds`, `.prompt_tokens`, `.right`, `.speed() -> float`; `.guessed`: tokens guessed ahead, and how many of them were right; `.known_tokens`: so many of these did not have to be computed: they were the beginning of the text before; `.prompt_speed() -> float`: tokens per second; `.seconds`: for the tokens after the first one; `.tokens`: written; the first one comes out of the prompt |
| `load(name: str, context: int = 4096, guess: bool = True) -> LLM` | loads a model: "gemma3:270m" and the like from Ollama's folder, or the path of a GGUF file |

## `llm.gguf`

GGUF, the file format of models for llama.cpp and Ollama: reads the description of a model and its tensors.

| Name | What it does |
|---|---|
| `Gguf` | an open GGUF file: its properties and its tensors. `.alignment`, `.file_size`, `.meta`, `.path`, `.version`; `.close()`: A closed file can still be asked for its metadata; `.data_start`: end of the header; `.floats(t: TensorInfo) -> list[f32]`: all values of a tensor. For the types F32 F16 BF16 F64 I8..I64 Q4_0 Q4_1 Q5_0 Q5_1 Q8_0 Q2_K Q3_K; `.read(t: TensorInfo) -> list[u8]`: the bytes of a tensor as they are in the file; `.tensors`: in the order of the file |
| `TensorInfo` | name, shape, kind and place of a tensor. `.count() -> int`, `.name`; `.kind`: number of the ggml type, see kind_name(); `.offset`: position in the file; `.shape`: as in the file: shape[0] is the length of a row, the last one changes slowest; `.size`: in bytes |
| `Texts` | the texts of a list without making a str of each: text k is data[at[k]:end[k]]. `.at`, `.data`, `.end` |
| `Meta` | the key/value pairs of the header. The get functions raise KeyError for a missing key unless there is a default, and ValueError for a value of another type. `.get_bool(key: str, default: bool? = None) -> bool`, `.get_float(key: str, default: float? = None) -> float`, `.get_floats(key: str, default: list[float]? = None) -> list[float]`, `.get_int(key: str, default: int? = None) -> int`, `.get_str(key: str, default: str? = None) -> str`, `.get_strs(key: str, default: list[str]? = None) -> list[str]`, `.keys() -> list[str]`, `.texts(key: str) -> Texts`; `.count(key: str) -> int`: number of elements of a list, 1 for a single value, 0 for a missing key; `.get_ints(key: str, default: list[int]? = None) -> list[int]`: A single value counts as a list with one element; `.kind(key: str) -> str`: "u32", "str", "list[f32]"..., or "" for a missing key |
| `kind_name(kind: int) -> str` | "Q4_K" for 12 |
| `kind_bytes(kind: int, n: int) -> int` | bytes of n values of this type; n must be a multiple of its block size (32 for Q8_0, 256 for Q4_K...) |
| `open_gguf(path: str) -> Gguf` | reads the header: metadata and the list of tensors |
| `decode(kind: int, data: list[u8], at: int, n: int, out: list[f32], to: int)` | decodes n values (whole blocks) of data[at:] into out[to:] |
| `find_model(name: str) -> str` | the path of the model file: `name` itself when it is a file, otherwise the model that Ollama has under this name ("gemma3:270m", "user/model:tag") |
| `find_blob(name: str, part: str) -> str` | the file of another part of a model of Ollama: "template", "params", "license", "projector" |

## `llm.kernels`

The arithmetic of language models: products of big quantised matrices with vectors, and the small functions between them.

| Name | What it does |
|---|---|
| `F32`, `F16`, `Q4_0`, `Q8_0`, `Q4_K`, `Q6_K`, `BF16` | the ways in which the numbers of a tensor are stored |
| `Matrix` | a matrix in one of these forms. `.at`, `.cols`, `.d`, `.kind`, `.rows`, `.s`, `.size`; `.data`: the panels, from data[at] on, which is a multiple of 64 in memory; `size` bytes each; `.mul(x: list[f32], n: int, out: list[f32])`: out[k * rows + r] = sum over c of W[r][c] * x[k * cols + c] for the n vectors in x; `.q`: the input vectors as 8-bit integers, their factors, and sums of neighbours; `.raw`: the bytes of the file, or empty when the matrix is packed; `.row(i: int, out: list[f32])`: row i -> out[0:cols] |
| `scale(f: f32, x: list[f32], i: int = 0, n: int? = None)`, `softmax(x: list[f32], i: int = 0, n: int? = None)` | multiply a list by a number, and turn a list into probabilities |
| `type_info(kind: int) -> (str, int, int)` | name of a type, columns per block, bytes per block |
| `row_bytes(kind: int, cols: int) -> int` | bytes of one row |
| `make_matrix(shape: list[int], kind: int, data: list[u8], lookup: bool = False) -> Matrix` | shape as in the file: [length of a row, number of rows]. `data` must not be changed afterwards |
| `dot(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None) -> f32` | these work on ranges of list[f32]: n elements from position i on (j in the second list); without n up to the end. In place, except dot |
| `axpy(f: f32, x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None)` | y[j + k] += f * x[i + k] |
| `gelu(x: list[f32], i: int = 0, n: int? = None)` | on all cores when there are many |
| `rms_norm(x: list[f32], w: list[f32], eps: f32, i: int = 0, n: int? = None)` | x / sqrt(mean of the squares + eps), then times the weights w if there are any (w[0] belongs to x[i]) |
| `attend(...)` | attention for n positions with `heads` heads of `dim` numbers. The query of head h at position t stands at q[(t * heads + h) * dim] |

## `llm.model`

The neural network of Gemma 3 and Gemma 4: from the numbers of the tokens to a score for every token that may come next.

| Name | What it does |
|---|---|
| `Model(g: Gguf, context: int = 4096, exact: bool = False)` | the weights and the settings of a model. `.add_drafter(g: Gguf)`, `.drafter`, `.exact`, `.layers`, `.vocab`; `.arch`: "gemma3" or "gemma4"; `.context`: tokens that fit in; `.draft(ids: list[int], row: int, most: int) -> list[int]`: up to `most` guesses for the tokens after `ids`; `.feed(ids: list[int], want: int = 1) -> list[f32]`: the scores for the token after `ids`; `.ids`: the tokens that are in the caches; `.known(ids: list[int], want: int = 1) -> int`: so many tokens of `ids` need no work because they are in the caches; `.reset()`: forgets all tokens, but keeps the memory; `.trace`: for tests: collects the vector of the last token at every stage, under the names of llama.cpp; `.width`: numbers per token |
| `Layer` | the matrices of one layer. `.cache`, `.down`, `.down_norm`, `.ffn_norm`, `.gate`, `.heads`, `.k`, `.k_norm`, `.kv_heads`, `.norm`, `.o`, `.o_norm`, `.out_scale`, `.ple_norm`, `.ple_out`, `.q`, `.q_norm`, `.scale`, `.up`, `.v`; `.dim`: numbers per head; `.own`: has keys and values of its own; `.ple_gate`: gemma 4: the vector per token and layer; `.window`: so many tokens are seen, 0: all |
| `BATCH` | tokens of a prompt that go through the network together. 64 are slower, 256 are not faster |
| `Cache` | keys and values of the tokens seen so far, of one layer. Row r holds the token first + r. Both are matrices in panels of 16 rows, as described in llm/kernels.cyp. `.at`, `.dim`, `.heads`, `.key_at`, `.keys`, `.put_value(r: int, x: list[f32], i: int)`, `.values`; `.can_rewind(n: int) -> bool`: can the cache go on after the first n tokens, as if the later ones had never come?; `.first`: the token in row 0; `.groups`: (dim + 15) // 16; `.put_key(r: int, x: list[f32], i: int)`: the keys and values of token r of the cache are the n * dim numbers of x from i on; `.reserve(begin: int, end: int, context: int)`: makes room for the tokens begin <= t < end; `.rows`: room for so many, a multiple of 16; `.window`: so many tokens are seen, 0: all |
| `Drafter` | the small network that comes with Gemma 4. It guesses the tokens after the next one from what the big one has computed. `.layers`, `.norm`, `.scores`, `.width`; `.after`: and back; `.before`: embedding and last vector of the model -> its own vector; `.embed`: its own table of tokens, only for the scores |
| `best(scores: list[f32], n: int, at: int = 0, size: int? = None) -> list[(int, float)]` | the n best tokens of a list of scores and the natural logarithm of their probabilities, best first |
| `Sampler(temperature: float = 0.0, top_k: int = 64, top_p: float = 0.95, min_p: float = 0.0, seed: int? = None)` | chooses the next token. With temperature 0 always the one with the largest score. Otherwise by chance, among the top_k best. `.min_p`, `.temperature`, `.top_k`, `.top_p`; `.choices(scores: list[f32], at: int = 0, n: int? = None) -> list[(int, float)]`: the tokens that can be chosen and their probabilities (not divided by the sum); `.pick(scores: list[f32], at: int = 0, n: int? = None) -> int`: from the n scores from position `at` on, without n up to the end of the list |

## `llm.tokenizer`

The tokenizer of a GGUF file: text to token numbers and back.

| Name | What it does |
|---|---|
| `Tokenizer(g: Gguf)` | text to token numbers and back. `.add_eos`, `.eos`, `.eot`, `.is_control(id: int) -> bool`, `.unk`; `.add_bos`: encode() starts with bos, ends with eos; `.bos`: begin of text, end of text, end of a turn in a chat, unknown; -1 when the model has none; `.bytes_of(id: int, special: bool = False) -> list[u8]`: the bytes that a token stands for; none for a control token unless `special`; `.chat_format`: "gemma3", "gemma4" or "" when chat_prompt() does not know the format; `.chat_prompt(messages: list[(str, str)], think: bool = False) -> list[int]`: the tokens of a conversation up to the point where the model answers, as Ollama writes it for this; `.chat_text(messages: list[(str, str)], think: bool = False) -> str`: the same as a text, without the token for the begin of text; `.decode(ids: list[int], special: bool = False) -> str`: the text of these tokens. Control tokens are left out unless `special`; `.encode(text: str, special: bool = True) -> list[int]`: with `special`, the names of control tokens in the text ("<end_of_turn>") become these tokens, and; `.is_end(id: int) -> bool`: True for the tokens after which a model has finished its answer; `.kind`: "llama" or "gemma4"; `.piece(id: int) -> str`: the text of a token as it is in the file: "▁the", "<0x0A>", "<bos>"; `.size`: number of tokens; `.stream(special: bool = False) -> Stream`: for tokens that arrive one at a time; `.token(text: str) -> int`: the number of the token with exactly this text, or -1 |
| `Stream` | turns tokens into text piece by piece: push() returns what has become complete, finish() what is left at the end. `.finish() -> str`, `.push(id: int) -> str` |

## `moderngl`

OpenGL 4.6 in the manner of Python's moderngl: programs, buffers, textures and framebuffers of the graphics card as objects. Examples are in [moderngl.md](games/moderngl.md).

| Name | What it does |
|---|---|
| `create_standalone_context(require: int = 0) -> Context`, `get_context() -> Context` | the older name of `create_context(standalone=True)`, and the context that is in use |
| `BLEND`, `DEPTH_TEST`, `CULL_FACE`, `RASTERIZER_DISCARD`, `PROGRAM_POINT_SIZE`, `FRAMEBUFFER_SRGB`, `PRIMITIVE_RESTART`, `NOTHING` | for `ctx.enable` |
| `POINTS`, `LINES`, `LINE_LOOP`, `LINE_STRIP`, `TRIANGLES`, `TRIANGLE_STRIP`, `TRIANGLE_FAN`, `LINES_ADJACENCY`, `LINE_STRIP_ADJACENCY`, `TRIANGLES_ADJACENCY`, `TRIANGLE_STRIP_ADJACENCY`, `PATCHES` | what the vertices form |
| `NEAREST`, `LINEAR`, `NEAREST_MIPMAP_NEAREST`, `LINEAR_MIPMAP_NEAREST`, `NEAREST_MIPMAP_LINEAR`, `LINEAR_MIPMAP_LINEAR` | the filter of a texture |
| `ZERO`, `ONE`, `SRC_COLOR`, `ONE_MINUS_SRC_COLOR`, `SRC_ALPHA`, `ONE_MINUS_SRC_ALPHA`, `DST_ALPHA`, `ONE_MINUS_DST_ALPHA`, `DST_COLOR`, `ONE_MINUS_DST_COLOR`, `CONSTANT_COLOR`, `ONE_MINUS_CONSTANT_COLOR`, `DEFAULT_BLENDING`, `ADDITIVE_BLENDING`, `PREMULTIPLIED_ALPHA`, `FUNC_*`, `MIN`, `MAX` | how a colour is mixed with the one that is there |
| `FIRST_VERTEX_CONVENTION`, `LAST_VERTEX_CONVENTION` | which vertex decides about flat values |
| `VERTEX_ATTRIB_ARRAY_BARRIER_BIT`, `ELEMENT_ARRAY_BARRIER_BIT`, `UNIFORM_BARRIER_BIT`, `TEXTURE_FETCH_BARRIER_BIT`, `SHADER_IMAGE_ACCESS_BARRIER_BIT`, `COMMAND_BARRIER_BIT`, `PIXEL_BUFFER_BARRIER_BIT`, `TEXTURE_UPDATE_BARRIER_BIT`, `BUFFER_UPDATE_BARRIER_BIT`, `FRAMEBUFFER_BARRIER_BIT`, `TRANSFORM_FEEDBACK_BARRIER_BIT`, `ATOMIC_COUNTER_BARRIER_BIT`, `SHADER_STORAGE_BARRIER_BIT`, `ALL_BARRIER_BITS` | for `ctx.memory_barrier` |
| `SRGB8_ALPHA8`, `R11F_G11F_B10F`, `RGB10_A2`, `RGB9_E5` | special formats of textures |
| `Error` | the exceptions of the module |
| `DEPTH_CLAMP` | these three are not in the Python package: nothing is cut off at the near and far plane; targets with an sRGB format convert linear colours |
| `SRGB8` | for ctx.texture(..., internal_format=) |
| `Buffer` | `.bind_to_storage_buffer(binding: int = 0, *, offset: int = 0, size: int = -1)`, `.bind_to_uniform_block(binding: int = 0, *, offset: int = 0, size: int = -1)`, `.ctx`, `.dynamic`, `.glo`, `.read(size: int = -1, *, offset: int = 0) -> bytes`, `.read_chunks(chunk_size: int, start: int, step: int, count: int) -> bytes`, `.size`, `.write(data, *, offset: int = 0)`; `.assign(index: int) -> (Buffer, int)`: for ctx.scope(uniform_buffers=...); `.clear(size: int = -1, *, offset: int = 0, chunk=None)`: fills with zeros, or with a pattern of 1, 2, 4, 8, 12 or 16 bytes; `.orphan(size: int = -1)`: new memory with undefined content: the card may go on reading the old one; `.read_into(buffer, size: int = -1, *, offset: int = 0, write_offset: int = 0)`: into another buffer (on the card), or into bytes; `.read_list(dtype, count: int = -1, *, offset: int = 0)`: the content as numbers: buffer.read_list(f32), buffer.read_list(u32, 10, offset=40); `.read_to(out, *, offset: int = 0)`: fills a list, also one of structs; `.release()`: deletes it now; every later use raises; `.to_json() -> json.Value`: what a list with buffers and texts makes of it, see vertex_array(); `.write_chunks(data, start: int, step: int, count: int)`: `count` pieces of the data, the first at `start`, each `step` bytes after the one before; `.write_part(data, start: int, count: int, *, offset: int = 0)`: only the elements [start:start + count] of the list |
| `MappedBuffer` | A buffer whose memory the processor sees for as long as it lives: writing is a copy, without a call of the driver. What the card has not read yet must not be overwritten. `.set_f32(offset: int, v: f32)`, `.write(data, *, offset: int = 0)`, `.write_part(data, start: int, count: int, *, offset: int = 0)`; `.set_u32(offset: int, v: u32)`: single numbers of 4 bytes; offset in bytes |
| `StreamBuffer` | data that is new in every frame. The buffer has several parts; begin() goes to the next one and waits until the card has read it. `.align`, `.begin()`, `.buffer`, `.end()`, `.release()`, `.write(data, align: int = 0) -> int`; `.size`: bytes of one part |
| `Fence` | A mark in the stream of commands. done: has the card come that far?. `.ctx`, `.done`; `.wait(timeout: float = 10.0) -> bool`: False when the time (in seconds) is over |
| `Uniform` | what prog["name"] gives: a uniform, a block of uniforms, a storage block, or an input of the vertex shader (`kind` tells which). `.array_length`, `.ctx`, `.gl_type`, `.location`, `.name`; `.binding`: the number that texture.use(number) or buffer.bind_to_uniform_block(number) refers to; `.dimension`: numbers in one element: 3 for a vec3; `.handle`: A texture by its handle (texture.get_handle()), without a unit; `.index`: number of the block; `.kind`: "uniform", "uniform block", "storage block", "attribute", "varying"; `.size`: bytes of the block; `.value`: A number, a tuple, a vector or matrix of glm; for arrays a list of them; `.write(data)`: the numbers as they lie in memory: 4 bytes each |
| `Program` | `.ctx`, `.geometry_output`, `.geometry_vertices`, `.get(name: str, default: Uniform? = None) -> Uniform?`, `.glo`, `.label`, `.release()`; `.binary() -> (int, bytes)`: the translated program, to skip the translation the next time: ctx.program_binary(format, data); `.geometry_input`: of a program with a geometry shader; `.is_transform`: has varyings for vao.transform(); `.set(name: str, value) -> bool`: sets a value if the program has the name: for code that works with several shaders |
| `ComputeShader` | `.local_size`; `.run(group_x: int = 1, group_y: int = 1, group_z: int = 1)`: starts group_x * group_y * group_z groups of the size that the shader names; `.run_indirect(buffer: Buffer, offset: int = 0)`: the numbers of groups are three u32 in a buffer |
| `VertexArray` | `.ctx`, `.glo`, `.index_buffer`, `.index_element_size`, `.instances`, `.mode`, `.program`, `.release()`; `.bind(...)`: one attribute from anywhere in a buffer; `.render(...)`: draws. first: number of the first vertex or index; base_vertex is added to every index; `.render_indirect(...)`: `count` draws whose numbers stand in a buffer, 5 u32 each; `.transform(...)`: runs the shaders and keeps the varyings of the program in a buffer, or in one buffer for each; `.vertices`: how many are drawn when render() does not say it |
| `Attachment` | what a framebuffer can draw into. `.components`, `.ctx`, `.depth`, `.dtype`, `.glo`, `.height`, `.release()`, `.samples`, `.width` |
| `Renderbuffer` | `.size` |
| `Layer` | one layer of a texture array, side of a cube or level of a texture, as a target. `.size`, `.texture` |
| `Texture` | `.anisotropy`, `.assign`, `.bind_to_image`, `.build_mipmaps`, `.clear`, `.compare_func`, `.filter`, `.get_handle`, `.layers`, `.levels`, `.read(*, level: int = 0, alignment: int = 1) -> bytes`, `.read_into(buffer, *, level: int = 0, alignment: int = 1, write_offset: int = 0)`, `.repeat_x`, `.repeat_y`, `.repeat_z`, `.set_border`, `.size`, `.swizzle`, `.use`; `.level(n: int) -> Layer`: A smaller level as a target of drawing; `.write(data, viewport=None, *, level: int = 0, alignment: int = 1, offset: int = 0)`: the whole picture, or a part: viewport is (width, height) or (x, y, width, height) |
| `TextureArray` | pictures of one size, numbered: the third coordinate of a sampler2DArray is the number. `.anisotropy`, `.assign`, `.bind_to_image`, `.build_mipmaps`, `.clear`, `.compare_func`, `.filter`, `.get_handle`, `.layers`, `.levels`, `.read(*, level: int = 0, alignment: int = 1) -> bytes`, `.read_into(buffer, *, level: int = 0, alignment: int = 1, write_offset: int = 0)`, `.read_layer(layer: int, *, level: int = 0, alignment: int = 1) -> bytes`, `.repeat_x`, `.repeat_y`, `.repeat_z`, `.set_border`, `.size`, `.swizzle`, `.use`, `.write_layer(layer: int, data, *, level: int = 0, alignment: int = 1)`; `.layer(i: int, level: int = 0) -> Layer`: one layer as a target of drawing: ctx.framebuffer(depth_attachment=shadows.layer(2)); `.write(data, viewport=None, *, level: int = 0, alignment: int = 1, offset: int = 0)`: everything, or the box (x, y, layer, width, height, layers) |
| `Texture3D` | `.depth_size` |
| `TextureCube` | six square pictures: right, left, top, bottom, front, back (+x -x +y -y +z -z). `.anisotropy`, `.assign`, `.bind_to_image`, `.build_mipmaps`, `.clear`, `.compare_func`, `.face(i: int, level: int = 0) -> Layer`, `.filter`, `.get_handle`, `.layers`, `.levels`, `.read(face: int, *, level: int = 0, alignment: int = 1) -> bytes`, `.repeat_x`, `.repeat_y`, `.repeat_z`, `.set_border`, `.size`, `.swizzle`, `.use`, `.write(face: int, data, viewport=None, *, level: int = 0, alignment: int = 1)` |
| `Sampler` | how a texture is read, apart from the texture: texture.use(3) and sampler.use(3). `.anisotropy`, `.assign(index: int) -> (Sampler, int)`, `.border_color`, `.clear(location: int = 0)`, `.compare_func`, `.ctx`, `.filter`, `.glo`, `.max_lod`, `.min_lod`, `.release()`, `.repeat_x`, `.repeat_y`, `.repeat_z`, `.texture`, `.use(location: int = 0)` |
| `Framebuffer` | `.color_attachments`, `.color_mask`, `.ctx`, `.depth_attachment`, `.depth_mask`, `.glo`, `.height`, `.is_complete`, `.read_into(...)`, `.release()`, `.samples`, `.size`, `.viewport`, `.width`; `.clear(...)`: fills all colours and the depth. attachment: only that colour; `.discard(attachment: int = -1)`: the content of an attachment is not needed any more (-1: the depth); `.read(...)`: the pixels as bytes, the lowest row first. attachment=-1 reads the depth, as f32; `.scissor`: nothing outside of this rectangle is changed. None: everything; `.use()`: from now on everything is drawn into this one |
| `Query` | with query: ...draws... then query.samples, query.primitives, query.elapsed (nanoseconds). Reading waits for the card; `ready` tells before. `.ctx`, `.elapsed`, `.primitives`, `.ready`, `.samples`; `.crender`: with query.crender: draws only if some samples of the query were visible |
| `ConditionalRender` | `.query` |
| `Timer` | the time the card needs for a part of every frame, without waiting for it: `ms` is the newest result that has arrived, a few frames old. with timer: ...draws. `.ctx`, `.ms`; `.results`: how many have arrived so far |
| `Scope` | A framebuffer, flags, textures and buffers that belong together: with scope: ...draws... The flags are as before afterwards. `.begin()`, `.ctx`, `.enable_only`, `.end()`, `.framebuffer`, `.samplers`, `.storage_buffers`, `.textures`, `.uniform_buffers` |
| `Context` | `.blend_color(r: float, g: float, b: float, a: float)`, `.blend_equation`, `.clear(...)`, `.clear_samplers(start: int = 0, end: int = -1)`, `.compute_shader(source: str) -> ComputeShader`, `.copy_buffer(dst: Buffer, src: Buffer, size: int = -1, *, read_offset: int = 0, write_offset: int = 0)`, `.cull_face`, `.debug`, `.depth_func`, `.depth_renderbuffer(size: (int, int), *, samples: int = 0, bits: int = 24) -> Renderbuffer`, `.depth_texture_cube(size: (int, int), *, bits: int = 24) -> TextureCube`, `.disable(flags: int)`, `.disable_direct(enum: int)`, `.enable(flags: int)`, `.extensions`, `.external_compute_shader(glo: int) -> ComputeShader`, `.external_texture(glo: int, size: (int, int), components: int, samples: int = 0, dtype: str = "f1") -> Texture`, `.fbo`, `.fence() -> Fence`, `.flush()`, `.front_face`, `.gc() -> int`, `.info`, `.line_width`, `.mapped_buffer(size: int) -> MappedBuffer`, `.max_anisotropy`, `.max_integer_samples`, `.max_samples`, `.max_texture_units`, `.multisample`, `.patch_vertices`, `.point_size`, `.program(...)`, `.provoking_vertex`, `.robust`, `.sampler(...)`, `.scissor`, `.scope(...)`, `.simple_vertex_array(...)`, `.texture3d(...)`, `.timer(frames: int = 5) -> Timer`, `.version_code`, `.viewport`, `.wireframe`; `.blend_func`: (source, target), or four numbers: the last two for alpha; `.blend_target(i: int, func: (int, int, int, int), equation: (int, int) = (0x8006, 0x8006))`: different blending for the colour i of a framebuffer with several; `.buffer(data=None, *, reserve: int = 0, dynamic: bool = False) -> Buffer`: making things; `.buffer_storage(data=None, *, reserve: int = 0, writable: bool = True) -> Buffer`: A buffer of a fixed size: the driver can place it better. writable=False: only the card changes it; `.changed()`: call it after other code has made OpenGL calls of its own; `.clip_control(zero_to_one: bool)`: depth in the space of the clipping goes from 0 to 1 instead of from -1 to 1; `.copy_framebuffer(dst, src: Framebuffer, *, smooth: bool = False, depth: bool = False)`: copies the picture (and the depth when both have one of the same kind). dst may be a texture; `.depth_texture(size: (int, int), data=None, *, samples: int = 0, alignment: int = 4, bits: int = 24) -> Texture`: bits: 16, 24, or 32 for floating point. For shadows: compare_func = "<=" and a sampler2DShadow; `.depth_texture_array(size: (int, int, int), *, bits: int = 24) -> TextureArray`: several depth textures of one size, for shadows in steps; `.detect_framebuffer(glo: int = -1) -> Framebuffer`: the one that other code has bound; `.enable_direct(enum: int)`: A number of OpenGL; `.enable_only(flags: int)`: settings; `.error`: information Name of the first error since the last question, "GL_NO_ERROR" if there was none; `.external_buffer(glo: int, size: int = -1) -> Buffer`: things that somebody else has made; they are not deleted here; `.external_program(glo: int) -> Program`: A linked program, for example one that the module gpu made of Cypra functions; `.finish()`: waits until the card has done everything; `.framebuffer(...)`: targets color_attachments: a texture, a renderbuffer, a layer, or a list of up to eight; `.group(name: str) -> _Group`: with ctx.group("shadows"): a name for the tools that show what happens on the card; `.includes`: texts for #include "name" in shaders; `.lost`: has the card been reset, for example because a shader ran too long? Then everything has to be made; `.memory_barrier(barriers: int = ALL_BARRIER_BITS, by_region: bool = False)`: what shaders have written into buffers and images is seen by everything after this; `.polygon_offset`: (factor, units): moves the depth of what is drawn, against flicker of decals and shadows; `.program_binary(format: int, data: bytes) -> Program?`: what program.binary() gave; None when the driver does not accept it any more (after an update); `.query(...)`: the rest; `.release()`: closes a context made with standalone=True; the others belong to their window; `.renderbuffer(size: (int, int), components: int = 4, *, samples: int = 0, dtype: str = "f1") -> Renderbuffer`: A target that no shader reads; `.reversed_depth(on: bool = True)`: depth from 1 (near) to 0 (far): with a depth texture of 32 bits distant surfaces do not flicker; `.screen`: the window. Without one, a framebuffer that nobody sees; `.simple_framebuffer(...)`: with a colour and a depth buffer; `.stream_buffer(size: int, frames: int = 3, align: int = 16) -> StreamBuffer`: size: the bytes that one frame needs at most; `.texture(...)`: levels: 0 makes one level and lets build_mipmaps() add the others as in Python; `.texture_array(...)`: (width, height, layers); `.texture_cube(...)`: data: the six pictures one after the other; `.vertex_array(...)`: ctx.vertex_array(prog, [(vbo, "3f 2f", "in_pos", "in_uv"), (instances, "16f/i", "in_model")], ibo) |
| `create_context(require: int = 0, standalone: bool = False, share: bool = False, debug: bool = False) -> Context` | the context of the window (see pygame.display), or with standalone=True one of its own without a window. require: the lowest version, 450 for 4.5. share=True |

**Differences from Python:** Numbers on the card have 4 bytes: a list of floats is sent as f32, a list of ints as i32. Lists of u8, u16, f32 ... and of structs go as they are. prog["name"].value reads a tuple of floats, also for a single number. Unknown names raise KeyError. buffer.read() gives bytes, buffer.read_list(f32) numbers. A context belongs to the thread that made it.

## `noise`

Noise: smooth random functions of a place, for landscapes, clouds, caves and textures. Names and results of the Python package `noise`. Examples are in [noise.md](games/noise.md).

| Name | What it does |
|---|---|
| `Generator(seed: int? = None)` | noise with a seed of its own. `.pnoise1(...)`, `.pnoise2(...)`, `.pnoise2_grid(...)`, `.pnoise2_points(...)`, `.pnoise3(...)`, `.pnoise3_grid(...)`, `.pnoise3_points(...)`, `.snoise3(x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float`, `.snoise3_points(...)`, `.snoise4(x, y, z, w, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float`; `.snoise2(...)`: with repeatx or repeaty the plane is rolled up to a cylinder in three or four dimensions, so that; `.snoise2_grid(...)`: A number for every pair of a position in xs and one in ys; `.snoise2_points(...)`: A number for every point (xs[i], ys[i]) or (xs[i], ys[i], zs[i]); `.snoise3_grid(...)`: out[(i * len(ys) + j) * len(zs) + k] belongs to xs[i], ys[j], zs[k] |
| `pnoise1(...)`, `pnoise2(...)`, `pnoise3(...)` | Perlin noise in one, two and three dimensions |
| `snoise2(...)`, `snoise3(x, y, z, octaves: int = 1, persistence: f32 = 0.5, lacunarity: f32 = 2.0) -> float`, `snoise4(...)` | simplex noise in two, three and four dimensions |
| `snoise2_grid(...)`, `pnoise2_grid(...)`, `snoise3_grid(...)`, `pnoise3_grid(...)` | a whole grid at once |
| `snoise2_points(...)`, `pnoise2_points(...)`, `snoise3_points(...)`, `pnoise3_points(...)` | many places at once |
| `positions(start: float, step: float, n: int) -> list[f32]` | start, start + step, start + 2 * step ... as coordinates for the functions on grids |

**Differences from Python:** pnoise also repeats for negative coordinates; snoise2 with repeatx or repeaty takes the exact sine, so it differs in the last digits. Coordinates must be below 2 ** 31, and above a million an f32 has hardly any digits left for the place inside a unit.

## `numpy.exceptions`

The exceptions of numpy that programs name

| Name | What it does |
|---|---|
| `AxisError`, `DTypePromotionError`, `TooHardError` | the exceptions of numpy |

## `numpy.fft`

Import numpy.fft, from numpy.fft import ...

## `numpy.linalg`

Import numpy.linalg, from numpy.linalg import ...

## `numpy.random`

Import numpy.random, from numpy.random import ...

## `numpy.testing`

Import numpy.testing, from numpy.testing import ...

## `pathlib`

Paths as objects, like Python's pathlib.

| Name | What it does |
|---|---|
| `Path(first="", second="", third="", fourth="", fifth="")` | the path of a file or a folder: `Path("a") / "b.txt"`. `.absolute() -> Path`, `.anchor`, `.as_posix() -> str`, `.as_uri() -> str`, `.chmod(mode: int)`, `.cwd() -> Path`, `.drive`, `.exists(follow_symlinks: bool = True) -> bool`, `.expanduser() -> Path`, `.glob(pattern: str, case_sensitive: bool? = None) -> Iterator[Path]`, `.home() -> Path`, `.is_absolute() -> bool`, `.is_dir(follow_symlinks: bool = True) -> bool`, `.is_block_device() -> bool`, `.is_char_device() -> bool`, `.is_fifo() -> bool`, `.is_socket() -> bool`, `.is_file(follow_symlinks: bool = True) -> bool`, `.is_junction() -> bool`, `.is_mount() -> bool`, `.is_relative_to(other) -> bool`, `.is_reserved() -> bool`, `.is_symlink() -> bool`, `.joinpath(*parts: str) -> Path`, `.lstat() -> _os.stat_result`, `.mkdir(mode: int = 511, parents: bool = False, exist_ok: bool = False)`, `.name`, `.open(mode = "r", buffering: int = -1, encoding: str? = None, errors: str? = None, newline: str? = None)`, `.parent`, `.parents`, `.parts`, `.read_bytes() -> list[u8]`, `.read_text(encoding: str? = None, errors: str? = None) -> str`, `.relative_to(other, walk_up: bool = False) -> Path`, `.rename(target) -> Path`, `.replace(target) -> Path`, `.resolve(strict: bool = False) -> Path`, `.rglob(pattern: str, case_sensitive: bool? = None) -> Iterator[Path]`, `.rmdir()`, `.root`, `.samefile(other_path) -> bool`, `.stat(follow_symlinks: bool = True) -> _os.stat_result`, `.readlink() -> Path`, `.symlink_to(target, target_is_directory: bool = False)`, `.hardlink_to(target)`, `.stem`, `.suffix`, `.suffixes`, `.touch(mode: int = 438, exist_ok: bool = True)`, `.unlink(missing_ok: bool = False)`, `.with_name(name: str) -> Path`, `.with_stem(stem: str) -> Path`, `.with_suffix(suffix: str) -> Path`, `.write_bytes(data: list[u8]) -> int`, `.write_text(data: str, encoding: str? = None, errors: str? = None, newline: str? = None) -> int`; `.full_match(pattern: str, case_sensitive: bool? = None) -> bool`: does the pattern, in which ** stands for any number of folders, fit the whole path?; `.iterdir() -> Iterator[Path]`: the entries of a folder, in the order of the system; `.match(path_pattern: str, case_sensitive: bool? = None) -> bool`: does the end of the path fit the pattern, or with an absolute pattern the whole path?; `.walk(top_down: bool = True) -> Iterator[(Path, list[str], list[str])]`: (folder, names of the folders in it, names of the files in it) for the whole tree |
| `PurePath`, `PosixPath`, `WindowsPath`, `PurePosixPath`, `PureWindowsPath` | other names of `Path` |

## `platform`

The computer and system that the program runs on, like Python's platform.

| Name | What it does |
|---|---|
| `system() -> str`, `node() -> str`, `release() -> str`, `version() -> str`, `machine() -> str`, `processor() -> str`, `architecture() -> (str, str)`, `platform(aliased: bool = False, terse: bool = False) -> str` | the operating system, the name of the computer and its processor |
| `uname() -> uname_result`, `uname_result` | all of it together |
| `uname_result` | `.machine`, `.node`, `.processor`, `.release`, `.system`, `.version` |
| `python_version() -> str`, `python_version_tuple() -> (str, str, str)`, `python_implementation() -> str`, `python_compiler() -> str` | 3.12, the version that Cypra follows |

## `pygame`

Windows, input and 2D drawing with the names of Python's pygame (2.x, with much of pygame-ce). Written in Cypra. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `version`, `get_init() -> bool`, `register_quit(f: fn() -> None)`, `get_error() -> str`, `get_sdl_version() -> (int, int, int)` | information about the module, and functions that run at the end |
| `init() -> (int, int)` | how many modules work and how many do not. The loudspeakers are opened when the first sound is made |
| `quit()` | closes the window |

**Differences from Python:** Color and the vectors are values, not objects; attributes of your own events are in event.dict; surfaces always have 32 bits per pixel; sizes are real pixels of the screen; Clock.tick keeps the rate exactly.

## `pygame.color`

Pygame.Color: a colour as four numbers from 0 to 255. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `pack(r: int, g: int, b: int, a: int = 255) -> u32` | a colour as one number |
| `Color(r, g=None, b=None, a: int = 255)` | a colour: from a name, `"#ff8800"`, or three or four numbers. `.a`, `.b`, `.cmy`, `.correct_gamma(gamma: float) -> Color`, `.g`, `.grayscale() -> Color`, `.premul_alpha() -> Color`, `.r`, `.rgb`, `.rgba`, `.update(r, g=None, b=None, a: int = 255)`; `.hsla`: hue, saturation, lightness, alpha; `.hsva`: hue 0 to 360, saturation, value (brightness), alpha 0 to 100; `.lerp(color, amount: float) -> Color`: from this colour (0.0) to the other one (1.0); `.normalize() -> (float, float, float, float)`: 0.0 to 1.0 for each channel, as shaders want it |
| `argb(c) -> u32` | anything that stands for a colour as 0xAARRGGBB, the form in which surfaces keep their pixels |

## `pygame.constants`

The constants of pygame: kinds of events, keys, flags. `import pygame` has them all, `from pygame.locals import *` too. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `K_*` | the keys, by the letter or the name on them |
| `KMOD_*` | shift, control, alt and the like |
| `KSCAN_*` | the keys by their place on the keyboard |
| `QUIT`, `ACTIVEEVENT`, `KEYDOWN`, `KEYUP`, `TEXTEDITING`, `TEXTINPUT`, `KEYMAPCHANGED`, `MOUSE*`, `JOY*`, `CLIPBOARDUPDATE`, `DROP*`, `AUDIODEVICE*`, `VIDEORESIZE`, `VIDEOEXPOSE`, `WINDOW*`, `USEREVENT`, `NUMEVENTS` | the kinds of events |
| `OPENGL`, `DOUBLEBUF`, `RESIZABLE`, `NOFRAME`, `SHOWN`, `HIDDEN`, `SCALED`, `FULLSCREEN`, `HWSURFACE`, `SWSURFACE`, `ANYFORMAT` | flags for `set_mode` |
| `SRCALPHA`, `SRCCOLORKEY`, `PREALLOC` | flags of a `Surface` |
| `BLEND_*` | how the pixels of two surfaces are combined |
| `GL_*` | for `display.gl_set_attribute` |
| `BUTTON_*`, `SYSTEM_CURSOR_*`, `HAT_*` | the buttons of the mouse, the forms of the pointer, and the directions of a hat |
| `NOEVENT` | kinds of events |
| `RLEACCEL` | without effect, like the next two |

## `pygame.display`

The window. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `init()`, `get_init() -> bool`, `quit()` | start and end |
| `get_surface() -> Surface?`, `update(rectangle=None, *more)`, `set_caption(title: str, icontitle: str = "")`, `get_caption() -> (str, str)`, `set_icon(surface: Surface)`, `get_window_size() -> (int, int)`, `get_active() -> bool`, `iconify() -> bool`, `maximize() -> bool`, `restore() -> bool`, `set_window_position(position: (int, int))`, `is_fullscreen() -> bool` | the window |
| `VideoInfo`, `get_num_displays() -> int`, `get_desktop_sizes() -> list[(int, int)]`, `list_modes(depth: int = 0, flags: int = 0, display: int = 0) -> list[(int, int)]`, `mode_ok(size: (int, int), flags: int = 0, depth: int = 0, display: int = 0) -> int`, `get_desktop_refresh_rates() -> list[int]`, `get_driver() -> str` | the screens |
| `VideoInfo` | `.bitsize`, `.bytesize`, `.current_h`, `.current_w`, `.hw`, `.wm` |
| `gl_set_attribute(flag: int, value: int)`, `gl_get_attribute(flag: int) -> int`, `set_vsync(vsync: int)` | settings of OpenGL |
| `set_clipboard(text: str) -> bool` | puts a text on the clipboard |
| `set_mode(size=(0, 0), flags: int = 0, depth: int = 0, display: int = 0, vsync: int = 0) -> Surface` | vsync 1: flip() waits for the screen; 0: it does not; -1: only when the program is fast enough |
| `flip()` | shows what has been drawn |
| `toggle_fullscreen() -> bool` | between the window and the full screen. The size comes with the next events |
| `Info() -> VideoInfo` | the size of the window, or of the screen when there is none yet |
| `get_display_scale(display: int = 0) -> float` | how much bigger than 1 pixel per point texts and buttons should be: 2.0 on a screen with 200 % |
| `get_clipboard() -> str` | the text of the clipboard |

## `pygame.draw`

Simple shapes. Each function gives the rectangle that it has changed. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `line(surface: Surface, color, start_pos, end_pos, width: int = 1) -> Rect`, `lines(surface: Surface, color, closed: bool, points, width: int = 1) -> Rect`, `aaline(...)`, `aalines(surface: Surface, color, closed: bool, points, blend: int = 1) -> Rect` | lines; `aa` is with smooth edges |
| `circle(...)`, `aacircle(surface: Surface, color, center, radius: float, width: int = 0) -> Rect`, `ellipse(surface: Surface, color, rect, width: int = 0) -> Rect`, `polygon(surface: Surface, color, points, width: int = 0) -> Rect` | figures; a `width` of 0 fills them |
| `rect(surface: Surface, color, rect, width: int = 0, border_radius: int = 0, border_top_left_radius: int = -1, border_top_right_radius: int = -1,` | width 0 fills. The radii of the corners make them round; a negative one means border_radius |
| `arc(surface: Surface, color, rect, start_angle: float, stop_angle: float, width: int = 1) -> Rect` | A part of an ellipse from one angle to the other, against the clock, in radians; 0 is on the right |

## `pygame.event`

What the user does, in the order in which it happened. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `pump()`, `peek(eventtype=None, pump: bool = True) -> bool`, `clear(eventtype=None, pump: bool = True)` | keep the window alive, look whether something waits, and forget what waits |
| `custom_type() -> int`, `event_name(type: int) -> str`, `set_allowed(type)`, `get_blocked(type) -> bool`, `get_grab() -> bool` | kinds of events |
| `get(eventtype=None, pump: bool = True, exclude=None) -> list[Event]` | all events that are waiting, or only those of some types (a number or a list); the others stay |
| `poll() -> Event` | the next event, or one of the type NOEVENT |
| `wait(timeout: int = 0) -> Event` | waits for the next event; with a timeout (ms) NOEVENT comes when there was none |
| `set_blocked(type)` | events of these types do not get into the queue; None: of all types |
| `set_grab(grab: bool)` | the mouse cannot leave the window. Together with mouse.set_visible(False) it becomes a device without a place, see mouse.set_relative_mode |
| `add_source(f: fn() -> None)` | for other devices: f is called at every pump and may post events |

## `pygame.font`

Text as surfaces, with the fonts of the system. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `Font(name=None, size: int = 20, bold: bool = False, italic: bool = False)` | a font in one size. `.align`, `.bold`, `.bold_file`, `.get_ascent() -> int`, `.get_bold() -> bool`, `.get_descent() -> int`, `.get_height() -> int`, `.get_italic() -> bool`, `.get_linesize() -> int`, `.get_point_size() -> int`, `.get_strikethrough() -> bool`, `.get_underline() -> bool`, `.italic`, `.name`, `.point_size`, `.render(text: str, antialias: bool, color, background=None, wraplength: int = 0) -> Surface`, `.set_bold(value: bool)`, `.set_italic(value: bool)`, `.set_point_size(size: int)`, `.set_strikethrough(value: bool)`, `.set_underline(value: bool)`, `.strikethrough`, `.underline`; `.glyph(key: int, antialias: bool = True) -> Glyph`: the picture of a glyph of layout(); `.layout(text: str) -> (list[Placed], int)`: the glyphs of one line from left to right, and its width. (The list is kept: do not change it); `.metrics(text: str) -> list[(int, int, int, int, int)]`: for each character: left, right, bottom and top edge of what is drawn, and the way to the next one; `.size(text: str) -> (int, int)`: width and height that render() will need |
| `get_default_font() -> str` | the name of the standard font |
| `init()`, `quit()`, `get_init() -> bool` | start and end |
| `FONT_LEFT`, `FONT_CENTER`, `FONT_RIGHT` | how lines are aligned |
| `Glyph` | the picture of one glyph: how much of each pixel it covers. `.height`, `.mask`, `.width`; `.left`: from the point on the base line; `.top`: upwards |
| `Placed` | A glyph in a line of text; x and y are the point on the base line. `.key`, `.x`, `.y` |
| `get_fonts() -> list[str]` | the names of the fonts of the system, in small letters without spaces |
| `match_font(name, bold: bool = False, italic: bool = False) -> str?` | the first of the names that exists as the system calls it, or None. name: "a,b" or a list |
| `SysFont(name, size: int, bold: bool = False, italic: bool = False) -> Font` | name: one of get_fonts(), several with commas between, or a list; the first that exists is taken, and the standard font when there is none |

## `pygame.image`

Pictures from files, into files and as bytes. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `save(surface: Surface, filename: str, namehint: str = "")`, `save_extended(surface: Surface, filename: str, namehint: str = "")` | write a picture to a file |
| `load_extended(file, namehint: str = "") -> Surface`, `get_extended() -> bool` | the same as `load`, and which formats there are |
| `tobytes(surface: Surface, format: str, flipped: bool = False) -> bytes`, `frombytes(data: bytes, size: (int, int), format: str, flipped: bool = False) -> Surface`, `fromstring(data: bytes, size: (int, int), format: str, flipped: bool = False) -> Surface`, `frombuffer(data: bytes, size: (int, int), format: str) -> Surface` | pixels as bytes, and back |
| `load(file, namehint: str = "") -> Surface` | A surface with alpha when the picture has some. `file`: a path, or the content of a file as bytes |
| `tostring(surface: Surface, format: str, flipped: bool = False) -> bytes` | the older names |

## `pygame.joystick`

Game controllers (Xbox and all others that Windows shows as such, up to four), through XInput. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `init()`, `quit()`, `get_init() -> bool`, `get_count() -> int` | start and end, and how many there are |
| `Joystick(id: int)` | a game controller. `.get_axis(axis_number: int) -> float`, `.get_button(button: int) -> bool`, `.get_guid() -> str`, `.get_hat(hat_number: int) -> (int, int)`, `.get_id() -> int`, `.get_init() -> bool`, `.get_instance_id() -> int`, `.get_name() -> str`, `.get_numaxes() -> int`, `.get_numballs() -> int`, `.get_numbuttons() -> int`, `.get_numhats() -> int`, `.init()`, `.quit()`, `.stop_rumble()`; `.get_power_level() -> str`: "empty", "low", "medium", "full", "wired" or "unknown"; `.rumble(low_frequency: float, high_frequency: float, duration: int) -> bool`: strengths from 0 to 1 of the heavy and the light motor, duration in milliseconds |
| `dead(value: float, zone: float = 0.15) -> float` | A rest position that is not exactly 0 becomes 0, and the way from `zone` to 1 becomes the way from 0 to 1. (Not in pygame) |

## `pygame.key`

The keyboard. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `get_pressed() -> ScancodeWrapper`, `get_just_released() -> ScancodeWrapper`, `get_focused() -> bool` | which keys are down, and does the window have the keyboard? |
| `get_mods() -> int`, `set_mods(mods: int)`, `get_repeat() -> (int, int)` | shift, control and the like, and repeating |
| `name(key: int) -> str`, `key_code(name: str) -> int` | from a key to its name, and back |
| `start_text_input()`, `stop_text_input()`, `set_text_input_rect(rect)` | typing text |
| `ScancodeWrapper` | is a key held? The index is a constant K_ |
| `get_just_pressed() -> ScancodeWrapper` | since the last pump (event.get() makes one) |
| `set_repeat(delay: int = 0, interval: int = 0)` | held keys send KEYDOWN again: the first time after `delay` ms, then every `interval` ms. Without arguments they do not |

## `pygame.locals`

From pygame.locals import *: the constants, Rect and Color. Examples are in [pygame.md](games/pygame.md).

## `pygame.mask`

The shape of a picture as bits, for collisions that are exact to the pixel. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `Mask(size, fill: bool = False)` | which pixels of a picture are solid, for collisions. `.centroid() -> (int, int)`, `.clear()`, `.copy() -> Mask`, `.count() -> int`, `.erase(other: Mask, offset)`, `.fill()`, `.get_at(pos: (int, int)) -> int`, `.get_rect() -> Rect`, `.get_size() -> (int, int)`, `.height`, `.invert()`, `.overlap_area(other: Mask, offset) -> int`, `.overlap_mask(other: Mask, offset) -> Mask`, `.set_at(pos: (int, int), value: int = 1)`, `.to_surface(...)`, `.width`; `.draw(other: Mask, offset)`: sets, or with erase() clears, what is set in the other one; `.outline(every: int = 1) -> list[(int, int)]`: the border as a list of points in the order of the clock; `.overlap(other: Mask, offset) -> (int, int)?`: the first pixel (row by row) that is set in both, when the other one lies at `offset` |
| `from_surface(surface: Surface, threshold: int = 127) -> Mask` | set where the picture is less than half transparent, or not of its colour key |
| `from_threshold(surface: Surface, color, threshold=(0, 0, 0, 255)) -> Mask` | set where the colour is closer to `color` than `threshold` |

## `pygame.math`

Vectors for places, speeds and directions. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `clamp(value: float, min: float, max: float) -> float`, `lerp(a: float, b: float, weight: float, do_clamp: bool = True) -> float`, `smoothstep(a: float, b: float, weight: float) -> float`, `invlerp(a: float, b: float, value: float) -> float`, `remap(i_min: float, i_max: float, o_min: float, o_max: float, value: float) -> float` | numbers between two ends |
| `Vector2(x=None, y=None)`, `Vector3(x=None, y=None, z=None)` | vectors with two and three numbers |
| `Vector2` | `.angle`, `.angle_to(o) -> float`, `.as_polar() -> (float, float)`, `.clamp_magnitude(max_length: float, min_length: float = 0.0) -> Vector2`, `.copy() -> Vector2`, `.cross(o) -> float`, `.distance_squared_to(o) -> float`, `.distance_to(o) -> float`, `.dot(o) -> float`, `.elementwise() -> Vector2`, `.from_polar(polar: (float, float))`, `.is_normalized() -> bool`, `.length() -> float`, `.length_squared() -> float`, `.lerp(o, t: float) -> Vector2`, `.magnitude() -> float`, `.magnitude_squared() -> float`, `.move_towards_ip(target, max_distance: float)`, `.normalize_ip()`, `.reflect(normal) -> Vector2`, `.reflect_ip(normal)`, `.rotate_ip(angle: float)`, `.rotate_rad(angle: float) -> Vector2`, `.scale_to_length(length: float)`, `.update(x=None, y=None)`, `.x`, `.y`, `.yx`; `.move_towards(target, max_distance: float) -> Vector2`: towards another one, by at most this distance; `.normalize() -> Vector2`: the same direction with length 1. ValueError for a vector without length; `.project(o) -> Vector2`: the part along another vector, and the mirror image at a wall with this normal; `.rotate(angle: float) -> Vector2`: degrees; from the x axis towards the y axis, which is clockwise on the screen |
| `Vector3` | `.angle_to(o) -> float`, `.clamp_magnitude(max_length: float, min_length: float = 0.0) -> Vector3`, `.copy() -> Vector3`, `.cross(o) -> Vector3`, `.distance_squared_to(o) -> float`, `.distance_to(o) -> float`, `.dot(o) -> float`, `.elementwise() -> Vector3`, `.is_normalized() -> bool`, `.length() -> float`, `.length_squared() -> float`, `.lerp(o, t: float) -> Vector3`, `.magnitude() -> float`, `.magnitude_squared() -> float`, `.move_towards_ip(target, max_distance: float)`, `.normalize_ip()`, `.reflect(normal) -> Vector3`, `.reflect_ip(normal)`, `.rotate_ip(angle: float, axis)`, `.rotate_x(angle: float) -> Vector3`, `.rotate_y(angle: float) -> Vector3`, `.rotate_z(angle: float) -> Vector3`, `.scale_to_length(length: float)`, `.update(x=None, y=None, z=None)`, `.x`, `.xy`, `.y`, `.z`; `.move_towards(target, max_distance: float) -> Vector3`: towards another one, by at most this distance; `.normalize() -> Vector3`: the same direction with length 1. ValueError for a vector without length; `.project(o) -> Vector3`: the part along another vector, and the mirror image at a wall with this normal; `.rotate(angle: float, axis) -> Vector3`: degrees around an axis |

## `pygame.mixer`

Sounds and music. Written in Cypra, output through WASAPI. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `init(...)`, `quit()`, `get_sdl_mixer_version(linked: bool = True) -> (int, int, int)` | start and end |
| `Sound(file=None, buffer: bytes? = None, array=None)` | a sound in memory. `.fadeout(time: int)`, `.get_length() -> float`, `.get_num_channels() -> int`, `.get_volume() -> float`, `.set_volume(value: float)`, `.stop()`; `.get_raw() -> bytes`: the samples in the format of init(); `.play(...)`: loops: how often it is repeated afterwards (-1: until stop); maxtime and fade_ms in milliseconds |
| `Channel(id: int)` | one of the places where a sound plays. `.fadeout(time: int)`, `.get_busy() -> bool`, `.get_endevent() -> int`, `.get_queue() -> Sound?`, `.get_sound() -> Sound?`, `.get_volume() -> float`, `.id`, `.pause()`, `.play(sound: Sound, loops: int = 0, maxtime: int = 0, fade_ms: int = 0, pitch: float = 1.0)`, `.stop()`, `.unpause()`; `.queue(sound: Sound)`: plays after the present sound, without a gap; at once when the channel is free; `.set_endevent(type: int = NOEVENT)`: the event type that is posted when a sound of this channel is over; `.set_pitch(pitch: float)`: not in pygame: 2 is an octave higher and twice as fast (0.05 to 16); `.set_place(at: (float, float, float), reach: float = 16.0)`: not in pygame: where the source is, seen from the listener: (right, up, back); `.set_source_location(angle: float, distance: float)`: as in pygame-ce: the angle in degrees, 0 in front, 90 to the right; distance 0 (near) to 255 (far); `.set_volume(left, right: float? = None)`: one number for both sides, or left and right; play() sets it back to 1 |
| `music` | long pieces that are read from a file while they play |
| `set_num_channels(count: int)`, `get_num_channels() -> int` | how many sounds can play at once |
| `get_busy() -> bool`, `stop()`, `pause()`, `unpause()`, `fadeout(time: int)` | all channels together |
| `pre_init(frequency: int = 44100, size: int = -16, channels: int = 2, buffer: int = 512, devicename: str? = None)` | the defaults of init() |
| `prepare()` | for pygame.init(): opens the device when the first sound is made |
| `get_init() -> (int, int, int)?` | (frequency, size, channels), or None before init() |
| `render(seconds: float) -> bytes` | after init(devicename="memory"): the next seconds of the mixture |
| `underruns() -> int` | how often the device had to wait for the mixing thread since init(): each time may be heard as a crackle |
| `held() -> int` | for tests: how many sounds the mixing thread has |
| `set_reserved(count: int) -> int` | the first `count` channels are not chosen by play() any more |
| `find_channel(force: bool = False) -> Channel?` | A free one; with force, when there is none, the one that plays for the longest time |

**Differences from Python:** WAV is the only file format; play() gives an optional channel, as in pygame, so test it before use; there are at most 256 channels; volumes are not rounded to 1/128; the functions work only on the main thread.

## `pygame.mouse`

Place, buttons and pointer of the mouse. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `get_pos() -> (int, int)`, `get_rel() -> (int, int)`, `get_pressed5() -> (bool, bool, bool, bool, bool)`, `get_just_released() -> (bool, bool, bool)`, `set_pos(x, y=None)` | the place, the way since the last question, and the buttons |
| `set_visible(value: bool) -> bool`, `get_visible() -> bool`, `get_focused() -> bool`, `set_relative_mode(enable: bool)`, `get_relative_mode() -> bool` | the pointer |
| `get_pressed(num_buttons: int = 3) -> (bool, bool, bool)` | three buttons (left, middle, right), or with num_buttons=5 use get_pressed5() |
| `get_just_pressed() -> (bool, bool, bool)` | since the last pump |
| `set_cursor(cursor, surface=None)` | one of the shapes SYSTEM_CURSOR_..., or a surface with the point that clicks: set_cursor((4, 4), surface) |

## `pygame.rect`

Pygame.Rect: a rectangle with sides parallel to the axes, made of whole numbers. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `Rect(left, top=None, width=None, height=None)` | a rectangle of whole numbers. `.bottom`, `.bottomleft`, `.bottomright`, `.center`, `.centerx`, `.centery`, `.clamp_ip(rect)`, `.collidedictall(rects)`, `.collidelistall(rects) -> list[int]`, `.collideobjectsall(objects, key=None)`, `.collidepoint(x, y=None) -> bool`, `.colliderect(rect) -> bool`, `.contains(rect) -> bool`, `.h`, `.height`, `.inflate_ip(x, y=None)`, `.midbottom`, `.midleft`, `.midright`, `.midtop`, `.move(x, y=None) -> Rect`, `.move_ip(x, y=None)`, `.right`, `.scale_by(x: float, y: float? = None) -> Rect`, `.scale_by_ip(x: float, y: float? = None)`, `.size`, `.top`, `.topright`, `.union_ip(rect)`, `.unionall(rects) -> Rect`, `.unionall_ip(rects)`, `.update(left, top=None, width=None, height=None)`, `.w`, `.width`, `.x`, `.y`; `.clamp(rect) -> Rect`: moved so that it lies inside of the other one, or in its middle if it is too big; `.clip(rect) -> Rect`: what two rectangles have in common; empty when they do not collide; `.clipline(a, b=None, c=None, d=None) -> ((int, int), (int, int))?`: the part of a line inside of the rectangle: ((x1, y1), (x2, y2)), or () in Python; `.collidedict(rects)`: the first entry of a dict whose value collides: (key, rectangle), or None; `.collidelist(rects) -> int`: number of the first rectangle in a list that collides, or -1; the numbers of all; `.collideobjects(objects, key=None)`: the same for objects with a field `rect`, or with a function that gives the rectangle of an object; `.copy() -> Rect`: methods ending in _ip change the rectangle itself ("in place"), the others give a new one; `.fit(rect) -> Rect`: as big as possible inside of the other one, with the same proportions; `.inflate(x, y=None) -> Rect`: bigger by x and y, around the same middle; `.left`: sides and middles; `.normalize()`: the same area without a negative width or height; `.topleft`: corners and middles as pairs; `.union(rect) -> Rect`: the smallest one around both |
| `rect_of(r) -> Rect` | anything that stands for a rectangle: a Rect, four numbers, two pairs, an object with a field `rect` |

## `pygame.sprite`

Things with a picture and a place, and groups of them. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `Sprite()` | a picture with a place. `.add(group: AbstractGroup)`, `.alive() -> bool`, `.groups() -> list[AbstractGroup]`, `.image`, `.layer`, `.rect`, `.remove(group: AbstractGroup)`, `.update(dt: float = 0.0)`; `.kill()`: out of all groups |
| `Group(*sprites: T)`, `AbstractGroup` | many sprites that are moved and drawn together |
| `Group` | `.add(sprite: T, *more: T)`, `.copy() -> Group[T]`, `.draw(surface: Surface) -> list[Rect]`, `.empty()`, `.extend(sprites: list[T])`, `.has(sprite: T) -> bool`, `.remove(sprite: T)`, `.sprites() -> list[T]`; `.clear(surface: Surface, bgd: Surface)`: puts the background back where sprites have been drawn; `.update(*args)`: calls update() of every sprite with these arguments |
| `collide_rect(left, right) -> bool`, `collide_rect_ratio(ratio: float)`, `collide_circle_ratio(ratio: float)`, `spritecollideany(sprite, group, collided=None)` | which sprites touch each other? |
| `GroupSingle(*sprites: T)` | at most one sprite: adding another one takes the first out. `.sprite` |
| `LayeredUpdates() -> Group[T]` | draws sprites with a smaller number in `layer` first |
| `collide_circle(left, right) -> bool` | with the field `radius`, or the circle around the rectangle |
| `collide_mask(left, right) -> (int, int)?` | exact to the pixel |
| `spritecollide(sprite, group, dokill: bool = False, collided=None)` | the sprites of the group that touch this one; dokill takes them out of all groups |
| `groupcollide(groupa, groupb, dokilla: bool, dokillb: bool, collided=None)` | {sprite of the first group: [those of the second that touch it]} |

## `pygame.surface`

Pygame.Surface: a picture in memory that can be drawn on. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `error` | `pygame.error` |
| `Surface(size, flags: int = 0, depth: int = 32, masks=None)` | a picture in memory. `.convert_alpha() -> Surface`, `.copy() -> Surface`, `.get_abs_offset() -> (int, int)`, `.get_abs_parent() -> Surface`, `.get_alpha() -> int`, `.get_bitsize() -> int`, `.get_bytesize() -> int`, `.get_clip() -> Rect`, `.get_colorkey() -> Color?`, `.get_flags() -> int`, `.get_height() -> int`, `.get_locked() -> bool`, `.get_losses() -> (int, int, int, int)`, `.get_masks() -> (int, int, int, int)`, `.get_offset() -> (int, int)`, `.get_parent() -> Surface?`, `.get_pitch() -> int`, `.get_shifts() -> (int, int, int, int)`, `.get_width() -> int`, `.height`, `.lock()`, `.map_rgb(color) -> int`, `.mustlock() -> bool`, `.set_at(pos, color)`, `.set_colorkey(color=None, flags: int = 0)`, `.size`, `.unlock()`, `.unmap_rgb(mapped_int: int) -> Color`, `.width`; `.blit(source: Surface, dest=(0, 0), area=None, special_flags: int = 0) -> Rect`: draws another surface. dest: the place of its left upper corner, or a rectangle; area; `.blits(blit_sequence, doreturn: bool = True) -> list[Rect]`: many at once: tuples (source, dest), (source, dest, area) or (source, dest, area, flags); `.convert(*format) -> Surface`: without alpha, with alpha. (All surfaces have the format of the screen already.); `.fblits(blit_sequence, special_flags: int = 0)`: the fastest way for many surfaces: pairs (source, (x, y)); `.fill(color, rect=None, special_flags: int = 0) -> Rect`: drawing Fills all or a part with one colour; gives the rectangle that has changed. special_flags; `.get_at(pos) -> Color`: single pixels; `.get_at_mapped(pos) -> int`: colours as numbers 0xAARRGGBB; `.get_bounding_rect(min_alpha: int = 1) -> Rect`: the smallest rectangle with everything that is not transparent; `.get_buffer() -> bytes`: the bytes of the pixels, in the order blue, green, red, alpha; `.get_rect(...)`: its rectangle, at (0, 0) or where the arguments say: surface.get_rect(center=(100, 50)); `.get_size() -> (int, int)`: size and format; `.premul_alpha() -> Surface`: colours multiplied by their alpha, for BLEND_PREMULTIPLIED; `.scroll(dx: int = 0, dy: int = 0)`: moves the picture; what is not covered stays as it was; `.set_alpha(value: int? = None, flags: int = 0)`: transparency The whole picture lets something shine through: 0 invisible, 255 as it is; `.set_clip(rect=None)`: nothing outside of this rectangle is changed; `.subsurface(left, top=None, width=None, height=None) -> Surface`: A part of this surface that can be used like a surface of its own: drawing on one changes the other; `.version`: A number that grows with every drawing: has a texture made of this surface to be sent again? |

## `pygame.time`

Clocks and pauses. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `wait(milliseconds: int) -> int`, `delay(milliseconds: int) -> int` | wait a number of milliseconds |
| `Clock` | keeps the number of pictures per second. `.dt`, `.get_rawtime() -> int`, `.get_time() -> int`, `.tick(framerate: float = 0) -> int`, `.tick_busy_loop(framerate: float = 0) -> int`; `.get_fps() -> float`: frames per second, the average of the last ten |
| `get_ticks() -> int` | milliseconds since the program has started |
| `set_timer(event, millis: int, loops: int = 0)` | posts an event (or one with this number) again and again; 0 stops it |

## `pygame.transform`

Turned, mirrored, bigger and smaller copies of surfaces. Every function gives a new surface; repeated changes lose quality, so start from the original each time. Examples are in [pygame.md](games/pygame.md).

| Name | What it does |
|---|---|
| `flip(surface: Surface, flip_x: bool, flip_y: bool) -> Surface`, `scale(surface: Surface, size, dest_surface: Surface? = None) -> Surface`, `scale_by(surface: Surface, factor, dest_surface: Surface? = None) -> Surface`, `smoothscale_by(surface: Surface, factor, dest_surface: Surface? = None) -> Surface` | turn over and change the size |
| `grayscale(surface: Surface) -> Surface`, `invert(surface: Surface) -> Surface`, `average_color(...)`, `average_surfaces(surfaces: list[Surface]) -> Surface`, `gaussian_blur(surface: Surface, radius: int, repeat_edge_pixels: bool = True) -> Surface` | change the colours |
| `smoothscale(surface: Surface, size, dest_surface: Surface? = None) -> Surface` | with mixed pixels. Colours count as much as they are opaque, so that no dark rim comes from transparent pixels |
| `rotate(surface: Surface, angle: float) -> Surface` | the new corners are transparent, or have the colour key; without alpha and key they have the colour of the first pixel |
| `rotozoom(surface: Surface, angle: float, scale: float) -> Surface` | turned and scaled at once, with mixed pixels; the result has alpha |
| `scale2x(surface: Surface, dest_surface: Surface? = None) -> Surface` | twice as big, with diagonal edges kept sharp (for pictures made of few pixels) |
| `chop(surface: Surface, rect) -> Surface` | without the columns and rows of a rectangle |
| `solid_overlay(surface: Surface, color, keep_alpha: bool = False) -> Surface` | everything that is visible in one colour |
| `box_blur(surface: Surface, radius: int, repeat_edge_pixels: bool = True) -> Surface` | each pixel becomes the average of its neighbours up to `radius` away |
| `laplacian(surface: Surface, dest_surface: Surface? = None) -> Surface` | edges: how much a pixel differs from its neighbours |
| `threshold(...)` | counts the pixels whose colour is at most `threshold` away from search_color, and paints the others (or with inverse_set these) with set_color |

## `quality`

Holds the frame rate of a game on every card: measures at the start and while the game runs, and says how good and how large the picture may be. Examples are in [quality.md](games/quality.md).

| Name | What it does |
|---|---|
| `Governor` | changes the quality of the picture, so that every picture is ready in time. `.card_ms`, `.changed`, `.cpu_ms`, `.end()`, `.level`, `.probing`, `.scale`, `.slow`; `.add(card_ms: float, cpu_ms: float = 0.0)`: the times of one frame in milliseconds: of the card, and of the processor without waiting; `.begin()`: around everything that a frame does, without waiting for the screen (the change of pictures); `.forget()`: forgets what was remembered; `.limits(least: float, most: float, level: int = -1)`: other limits of the scale for one level, or for all; `.restart()`: search again, for example after a change of the settings or of the window |

## `queue`

Queues between threads, like Python's queue. They also work without threads.

| Name | What it does |
|---|---|
| `Queue(maxsize: int = 0)`, `SimpleQueue()` | a queue between threads, first in first out |
| `Queue` | `.empty() -> bool`, `.full() -> bool`, `.get(block: bool = True, timeout: float? = None) -> T`, `.get_nowait() -> T`, `.maxsize`, `.put(item: T, block: bool = True, timeout: float? = None)`, `.put_nowait(item: T)`, `.qsize() -> int`, `.task_done()`, `.unfinished_tasks`; `.join()`: waits until task_done() was called for everything that was put |
| `Empty`, `Full`, `ShutDown` | the exceptions |
| `LifoQueue` | last in, first out |
| `PriorityQueue` | the smallest first. `.qsize() -> int` |

## `requests`

HTTP for people, with the names of Python's requests but without Python: http and https over the module http.

| Name | What it does |
|---|---|
| `get(...)`, `head(...)`, `options(...)`, `delete(...)` | requests without content |
| `post(...)`, `put(...)`, `patch(...)` | requests with content |
| `Response` | the answer |
| `Session` | many requests that share connections, cookies and headers. `.auth`, `.close()`, `.delete(...)`, `.get(...)`, `.head(...)`, `.headers`, `.max_redirects`, `.options(...)`, `.params`, `.patch(...)`, `.post(...)`, `.put(...)`, `.request(...)`, `.verify` |
| `request(method: str, url: str, params=_Nothing(), data=b"", json=_Nothing(), headers: dict[str, str] = {}, timeout: float? = None,` | one request on a connection of its own; the arguments are those of Session.request |

**Differences from Python:** the timeout is 30 seconds unless given; `data` is a dict, text or bytes; auth is a pair (user, password); there are no cookies kept in a session, no files=, proxies= or hooks. Everything that fails is a RequestException.

## `requests.exceptions`

The exceptions of the module requests.

| Name | What it does |
|---|---|
| `ConnectionError`, `SSLError`, `Timeout`, `TooManyRedirects`, `InvalidURL`, `InvalidSchema`, `MissingSchema` | the exceptions; all derive from `RequestException` |

## `simd`

Fast loops over lists of numbers: several elements per instruction (SIMD).

| Name | What it does |
|---|---|
| `outside(i: int, n: int, size: int) -> Never`, `check(size: int, i: int, n: int)` | do the lists fit together? |
| `dot(x: list[T], y: list[T], i: int = 0, j: int = 0, n: int? = None)`, `sum(x: list[T], i: int = 0, n: int? = None)`, `argmax(x: list[f32], i: int = 0, n: int? = None) -> int`, `scale(f: f32, x: list[f32], i: int = 0, n: int? = None)`, `exp(x: list[f32], i: int = 0, n: int? = None)`, `tanh(x: list[f32], i: int = 0, n: int? = None)` | loops over lists of numbers with the widest vectors of the processor |
| `width() -> int` | bytes of a vector: 64, 32 or 16. The variable CYPRA_SIMD of the environment can limit it, to try the others |
| `dot_u8i8(x: list[u8], y: list[i8], i: int = 0, j: int = 0, n: int? = None) -> int` | exact: the sum of x[k] * y[k] as an int |
| `max(x: list[f32], i: int = 0, n: int? = None) -> f32` | the largest element and its position (of several the first). NaN does not count; ValueError for an empty range |
| `axpy(f: f32, x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None)` | y[k] += f * x[k] |
| `add(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None)` | y[k] += x[k] |
| `mul(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None)` | y[k] *= x[k] |
| `copy(x: list[f32], y: list[f32], i: int = 0, j: int = 0, n: int? = None)` | y[k] = x[k]; here the ranges may overlap |
| `fill(f: f32, x: list[f32], i: int = 0, n: int? = None)` | the others change x in place: x[k] = f, x[k] *= f, x[k] = e ** x[k]  |
| `gelu(x: list[f32], i: int = 0, n: int? = None)` | x * P(X <= x) for a normal distribution, in the approximation with tanh that neural networks use |
| `softmax(x: list[f32], i: int = 0, n: int? = None)` | e ** x[k] / sum of all e ** x[k] |
| `rows_dot(a: list[f32], step: int, rows: int, x: list[f32], n: int, out: list[f32], p: int = 0, i: int = 0, j: int = 0)` | `a` holds rows of a matrix, `step` elements apart, the first one at p. out[j + r] = dot(row r, x[i:i + n]) |
| `rows_sum(w: list[f32], a: list[f32], step: int, rows: int, n: int, out: list[f32], i: int = 0, p: int = 0, j: int = 0)` | out[j + c] += sum over r of w[i + r] * a[p + r * step + c] for c < n |

## `socket`

Network connections as in Python's socket: TCP and UDP over IPv4 and IPv6.

| Name | What it does |
|---|---|
| `socket(family: int = 2, type: int = 1, proto: int = 0)`, `SocketType` | a socket for TCP or UDP |
| `socket` | `.bind(address: (str, int))`, `.close()`, `.connect(address: (str, int))`, `.detach() -> int`, `.family`, `.fileno() -> int`, `.getblocking() -> bool`, `.getpeername() -> (str, int)`, `.getsockname() -> (str, int)`, `.getsockopt(level: int, optname: int) -> int`, `.gettimeout() -> float?`, `.listen(backlog: int = 128)`, `.proto`, `.recv_into(buffer: list[u8], nbytes: int = 0) -> int`, `.recvfrom(bufsize: int, flags: int = 0) -> (list[u8], (str, int))`, `.send(data: list[u8], flags: int = 0) -> int`, `.sendall(data: list[u8], flags: int = 0)`, `.setblocking(flag: bool)`, `.setsockopt(level: int, optname: int, value: int)`, `.settimeout(value: float?)`, `.shutdown(how: int)`, `.type`; `.accept() -> (socket, (str, int))`: (connection, (host, port)); `.connect_ex(address: (str, int)) -> int`: 0, or the number of the error; `.makefile(mode = "r", buffering: int? = None, encoding: str? = None, newline: str? = None)`: A file that reads from and writes to the connection; the mode has to be written in the call; `.recv(bufsize: int, flags: int = 0) -> list[u8]`: 1 to bufsize bytes; empty when the other side has closed the connection; `.sendto(data: list[u8], address, more=None) -> int`: sendto(data, address) or sendto(data, flags, address) |
| `SocketFile` | what `makefile` returns. `.close()`, `.closed`, `.flush()`, `.read(size: int = -1) -> T`, `.readline(limit: int = -1) -> T`, `.readlines() -> list[T]`, `.write(data: T) -> int` |
| `create_connection(...)`, `create_server(...)` | a client and a server in one step |
| `setdefaulttimeout(timeout: float?)`, `getdefaulttimeout() -> float?` | the time limit of new sockets |
| `gethostname() -> str`, `getfqdn(name: str = "") -> str`, `gethostbyname(hostname: str) -> str` | names of computers |
| `inet_aton(ip_string: str) -> list[u8]`, `inet_ntoa(packed_ip: list[u8]) -> str`, `inet_pton(address_family: int, ip_string: str) -> list[u8]`, `inet_ntop(address_family: int, packed_ip: list[u8]) -> str`, `htons(x: int) -> int`, `ntohs(x: int) -> int`, `htonl(x: int) -> int`, `ntohl(x: int) -> int` | addresses and numbers as bytes |
| `error`, `timeout`, `gaierror`, `herror` | the exceptions |
| `AF_UNSPEC`, `AF_INET`, `AF_INET6`, `SOCK_STREAM`, `SOCK_DGRAM`, `SOL_SOCKET`, `SO_REUSEADDR`, `SO_REUSEPORT`, `SO_KEEPALIVE`, `SO_BROADCAST`, `SO_RCVBUF`, `SO_SNDBUF`, `SO_ERROR`, `IPPROTO_IP`, `IPPROTO_TCP`, `IPPROTO_UDP`, `IPPROTO_IPV6`, `TCP_NODELAY`, `SHUT_RD`, `SHUT_WR`, `SHUT_RDWR`, `SOMAXCONN`, `INADDR_ANY`, `has_ipv6` | constants |
| `getaddrinfo(host: str, port: int, family: int = 0, type: int = 1, proto: int = 0, flags: int = 0) -> list[(int, int, int, str, (str, int))]` | (family, type, proto, canonical name, (host, port)) for the first address |

**Differences from Python:** a TCP server gets its address at listen(), not at bind(); SO_REUSEADDR is always as it should be, and most other options are accepted without effect. There are no Unix sockets and no raw sockets. Encryption: net.connect_tls().

## `synth`

Sounds made by calculation: tones, noise, envelopes, filters, echoes. For games, alarms and experiments; no recordings needed. Examples are in [sound.md](games/sound.md).

| Name | What it does |
|---|---|
| `RATE` | samples per second |
| `Samples` | a sound as a list of numbers |
| `silence(seconds: float) -> Samples`, `sine(freq: float, seconds: float, to: float? = None, volume: float = 1.0) -> Samples` | sounds to begin with |
| `gain(x: Samples, volume: float) -> Samples`, `lowpass(x: Samples, freq: float, q: float = 0.707, to: float? = None) -> Samples`, `highpass(x: Samples, freq: float, q: float = 0.707, to: float? = None) -> Samples`, `bandpass(x: Samples, freq: float, q: float = 2.0, to: float? = None) -> Samples` | change a sound |
| `join(*sounds: Samples) -> Samples`, `save(path: str, x: Samples, right: Samples? = None)` | one sound after the other, and writing a file |
| `tone(shape: str, freq: float, seconds: float, to: float? = None, vibrato: (float, float) = (0.0, 0.0), volume: float = 1.0) -> Samples` | A wave of the shape "sine", "triangle", "square" or "saw". With `to` the frequency glides there; vibrato = (times per second, share of the frequency) |
| `noise(seconds: float, seed: int = 1, color: str = "white", volume: float = 1.0) -> Samples` | all frequencies at once. color: "white" (equally loud), "pink" (softer towards high ones, like rain), "brown" (much softer, like a distant storm); both go a little over 1 |
| `fade(x: Samples, attack: float = 0.002, half: float = 0.1) -> Samples` | from 0 to full within `attack`, then half as loud after every `half` seconds; the last 5 ms go to 0, so that nothing clicks |
| `envelope(x: Samples, attack: float = 0.01, decay: float = 0.1, sustain: float = 0.7, release: float = 0.1) -> Samples` | the four parts of a note: up within `attack`, down to the level `sustain` within `decay`, hold, and to 0 in the last `release` seconds |
| `tremolo(x: Samples, rate: float, depth: float = 0.5) -> Samples` | louder and softer, `rate` times per second, down to 1 - depth |
| `normalize(x: Samples, peak: float = 0.9) -> Samples` | so loud that the loudest number is `peak` |
| `distort(x: Samples, drive: float = 3.0) -> Samples` | rounder and louder, like an amplifier at its limit: `drive` 1 changes little, 10 much |
| `mix(*sounds: Samples) -> Samples` | all at the same time; the length is the one of the longest |
| `add(x: Samples, y: Samples, seconds: float, volume: float = 1.0, wrap: bool = False) -> Samples` | `y` on top of `x`, beginning `seconds` after the start; the result is longer when y ends later. wrap: what runs over the end goes on at the beginning, for loops |
| `loop(x: Samples, seconds: float = 0.5) -> Samples` | without a seam when it is repeated: the last `seconds` are blended into the beginning and cut off |
| `speed(x: Samples, factor: float) -> Samples` | another pitch and length together: 2 is an octave higher and half as long |
| `echo(x: Samples, delay: float, feedback: float = 0.4, times: int = 4) -> Samples` | repetitions, each `feedback` times as loud as the one before |
| `reverb(x: Samples, seconds: float = 1.2, amount: float = 0.3) -> Samples` | the sound of a hall or cave: four combs and two all-pass filters (Manfred Schroeder). seconds: until the hall is 1000 times softer |
| `to_wav(x: Samples, right: Samples? = None) -> bytes` | as a WAV file with 16 bits; right: a second channel |

## `threading`

Several things at the same time, like Python's threading.

| Name | What it does |
|---|---|
| `Thread(group=None, target=None, name: str? = None, args=(), kwargs: Keywords = None, daemon: bool? = None, **_kw)` | a function that runs beside the others: `Thread(target=f, args=(1,))`. `.daemon`, `.getName() -> str`, `.ident`, `.isDaemon() -> bool`, `.is_alive() -> bool`, `.join(timeout: float? = None)`, `.name`, `.native_id`, `.setDaemon(daemonic: bool)`, `.setName(name: str)`, `.start()`; `.run()`: what the thread does; subclasses may replace it |
| `Lock`, `Semaphore(value: int = 1)`, `BoundedSemaphore(value: int = 1)`, `Event`, `Condition(lock=None)`, `Barrier(parties: int, action: (fn() -> None)? = None, timeout: float? = None)` | threads that wait for each other |
| `Lock` | `.acquire(blocking: bool = True, timeout: float = -1.0) -> bool`, `.locked() -> bool`, `.release()` |
| `Semaphore` | `.acquire(blocking: bool = True, timeout: float? = None) -> bool`, `.release(n: int = 1)` |
| `Event` | `.clear()`, `.is_set() -> bool`, `.set()`, `.wait(timeout: float? = None) -> bool` |
| `Condition` | `.acquire(blocking: bool = True, timeout: float = -1.0) -> bool`, `.notify(n: int = 1)`, `.notifyAll()`, `.notify_all()`, `.release()`, `.wait(timeout: float? = None) -> bool`, `.wait_for(predicate: fn() -> bool, timeout: float? = None) -> bool` |
| `Barrier` | `.abort()`, `.broken`, `.n_waiting`, `.parties`, `.reset()`, `.wait(timeout: float? = None) -> int` |
| `main_thread() -> Thread`, `current_thread() -> Thread`, `currentThread() -> Thread`, `get_ident() -> int`, `get_native_id() -> int` | which thread is this? |
| `enumerate() -> list[Thread]`, `active_count() -> int`, `activeCount() -> int` | the threads that run |
| `stack_size(size: int = 0) -> int`, `TIMEOUT_MAX` | always 0, and the longest time limit |
| `ExceptHookArgs` | what `excepthook` is given. `.exc_type`, `.exc_value`, `.thread` |
| `ThreadError`, `BrokenBarrierError` | the exceptions |
| `RLock` | the thread that holds it may take it again. `.acquire(blocking: bool = True, timeout: float = -1.0) -> bool`, `.release()` |
| `Timer(interval: float, function, args=(), kwargs: Keywords = None, **_kw)` | calls a function after some seconds, unless cancel() comes first. `.cancel()`, `.finished`, `.interval`, `.run()` |

## `traceback`

Texts about exceptions, like Python's traceback.

| Name | What it does |
|---|---|
| `print_exc(limit: int? = None, file=None, chain: bool = True)`, `print_exception(...)`, `format_exception_only(exc, value=None) -> list[str]` | the exception that is being handled, printed or as text |
| `format_exc(limit: int? = None, chain: bool = True) -> str` | the exception that is being handled, as Python would print it |
| `format_exception(exc, value=None, tb=None, limit: int? = None, chain: bool = True) -> list[str]` | both forms of Python: format_exception(e) and format_exception(type(e), e, tb) |

## `urllib.error`

What the functions of urllib.request raise.

| Name | What it does |
|---|---|
| `URLError`, `ContentTooShortError` | the exceptions |
| `URLError` | `.reason` |
| `HTTPError` | the server answered with a status that says no; it can be read like the answer. `.close()`, `.code`, `.geturl() -> str`, `.headers`, `.info() -> _http.Headers`, `.msg`, `.read() -> list[u8]`, `.status`, `.url` |

## `urllib.parse`

Parts of URLs and their encoding, like Python's urllib.parse.

| Name | What it does |
|---|---|
| `quote_from_bytes(bs: list[u8], safe: str = "/") -> str`, `quote_plus(string, safe: str = "", encoding: str? = None, errors: str? = None) -> str`, `unquote_to_bytes(string: str) -> list[u8]`, `unquote(string: str, encoding: str = "utf-8", errors: str = "replace") -> str`, `unquote_plus(string: str, encoding: str = "utf-8", errors: str = "replace") -> str` | characters as `%20` and back; `plus` writes a space as `+` |
| `parse_qsl(...)`, `parse_qs(...)` | the part after `?` as pairs, or as a dictionary |
| `urlsplit(url: str, scheme: str = "", allow_fragments: bool = True) -> SplitResult`, `urlparse(url: str, scheme: str = "", allow_fragments: bool = True) -> ParseResult`, `urlunsplit(components) -> str`, `urlunparse(components) -> str` | a link in its parts, and put together again |
| `ParseResult`, `SplitResult` | the parts of a link |
| `ParseResult` | `.fragment`, `.geturl() -> str`, `.hostname`, `.netloc`, `.params`, `.password`, `.path`, `.port`, `.query`, `.scheme`, `.username` |
| `SplitResult` | `.fragment`, `.geturl() -> str`, `.hostname`, `.netloc`, `.password`, `.path`, `.port`, `.query`, `.scheme`, `.username` |
| `urldefrag(url: str) -> DefragResult`, `DefragResult` | the link without the part after `#` |
| `DefragResult` | `.fragment`, `.geturl() -> str`, `.url` |
| `quote(string, safe: str = "/", encoding: str? = None, errors: str? = None) -> str` | %XX for every byte but letters, digits, "_.-~" and the characters of `safe`; `string` is a text or bytes |
| `urlencode(query: Items, doseq = False, safe: str = "", quote_via: (fn(str, str) -> str)? = None) -> str` | a=1&b=x+y from a dict or a list of pairs; the values are texts or numbers, with doseq=True also lists of them |
| `urljoin(base: str, url: str, allow_fragments: bool = True) -> str` | the URL that `url`, found in the page `base`, leads to |

## `urllib.request`

Opening URLs, like Python's urllib.request, on top of the module http. For anything but a simple download use the module requests.

| Name | What it does |
|---|---|
| `urlopen(url, data: list[u8]? = None, timeout: float = 30) -> HTTPResponse` | opens a link for reading |
| `Request` | a request with a method, headers and content. `.add_header(key: str, val: str)`, `.data`, `.full_url`, `.get_full_url() -> str`, `.get_header(header_name: str, default: str? = None) -> str?`, `.get_method() -> str`, `.has_header(header_name: str) -> bool`, `.headers`, `.method` |
| `pathname2url(pathname: str) -> str`, `url2pathname(url: str) -> str` | file names in links |
| `HTTPResponse(data: list[u8])` | the answer: a file in memory with status, headers and url. `.code`, `.getcode() -> int`, `.getheader(name: str, default: str? = None) -> str?`, `.getheaders() -> list[(str, str)]`, `.geturl() -> str`, `.headers`, `.info() -> _http.Headers`, `.msg`, `.reason`, `.status`, `.url` |
| `urlretrieve(url: str, filename: str? = None, reporthook: (fn(int, int, int) -> None)? = None, data: list[u8]? = None) -> (str, _http.Headers)` | stores the content of a URL in a file and returns its name and the headers |

## `warnings`

Messages about things that are not errors, like Python's warnings. They go to stderr.

| Name | What it does |
|---|---|
| `warn(message, category=UserWarning, stacklevel: int = 1, source=None)`, `warn_explicit(message, category, filename: str, lineno: int)` | print a warning to the standard error output, the same text only once |
| `simplefilter(action: str, category=Warning, lineno: int = 0, append: bool = False)`, `filterwarnings(...)`, `resetwarnings()` | which warnings are shown, ignored or raised |
| `WarningMessage` | a warning that was caught. `.message`; `.category`: the name |
| `catch_warnings(record: bool = False, action: str? = None)` | inside of the block the filters may be changed; with record=True the warnings are collected in a list. `.record` |

## `wave`

WAV files, with the names of Python's module.

| Name | What it does |
|---|---|
| `WAVE_FORMAT_PCM` | the only format |

**Differences from Python:** one class reads and writes, so Wave_read and Wave_write are the same; the file is kept in memory while it is open and written by close() or at the end of 'with'; getmarkers() does not exist.

## `web`

Web sites: components, forms, tables, charts and movement, and a server that protects them. Pages are made on the server, and most need no script at all. This module only describes the package; import what you need from the modules below.

| Module | What is in it |
|---|---|
| [web.app](#webapp) | the server of the site, and the page that answers a request |
| [web.ui](#webui) | components: navigation, cards, dialogs, menus, and how they are arranged |
| [web.forms](#webforms) | forms that are checked on the server |
| [web.data](#webdata) | tables that can be sorted, with pages |
| [web.charts](#webcharts) | bars, lines, donuts and small trends as SVG |
| [web.motion](#webmotion) | movement: on arrival, while scrolling, under the pointer |
| [web.theme](#webtheme) | colours, corners and fonts of the whole site |
| [web.icons](#webicons) | the icons |
| [web.core](#webcore), [web.secure](#websecure), [web.spring](#webspring) | what the others are made of: for components of your own |

```python
import http, secrets
from web.app import App, Ctx
from web.theme import theme
from web.ui import navbar, Nav, hero, button

def home(ctx: Ctx): return ctx.page("Home", navbar("Acme", [Nav("Home", "/")]), hero("Hello", ctx.query("words", "A page"), button("Sign up", "/signup")))

def site() -> App:
    app = App(theme(brand="#1f6f5c"), secrets.token_bytes(32))
    app.get("/", home)
    return app                                  # site().serve(port=8000) is all that a real program needs

def run(server: http.Server): server.serve_forever()
server = site().build(0)                        # here: a free port and a thread, to look at the page
task = spawn run(server)
page = http.get(server.url, params={"words": "<script>alert(1)</script>"})
print(page.status, page.headers["X-Frame-Options"], "<script" in page.text, "&lt;script&gt;" in page.text)
server.close()
task.join()
```
```text
200 DENY False True
```

[examples/website.cyp](../examples/website.cyp) is a whole site with every component.

What the package does for safety:

- A text is always text: every component escapes it. Only `unsafe_trust_html` and `theme(unsafe_css=...)` take markup and styles as they are.
- Every answer carries a strict Content-Security-Policy. A page allows no script, unless it has a button that opens a dialog, a drawer or a search, a copy button, a carousel or an effect of the pointer: then it allows the one script of the package, by its hash.
- Every POST is refused unless it has the token of a form that this visitor was shown, and does not come from another site. When only the token is not the right one (two pages opened at once at the first visit), a form of `App.form` is shown again with what was typed.
- The errors of a handler stand in the log, not in the page.

Every connection has its own copy of the lists and objects that the handlers use from outside of them. A list in the memory is therefore no place for what visitors send: keep it in a file, in a database, or in a task that owns it and is asked through a `Channel`. When a handler changes such data, the program says so as soon as the server starts.

Data that all visitors share belongs to one task:

```python
import http, secrets, threading
from web.app import App, Ctx
from web.theme import theme
from web.ui import text

struct Ask:
    words: str                       # "" only asks for the list
    answer: Channel[list[str]]

def keeper(asks: Channel[Ask]):
    notes: list[str] = []
    for a in asks:
        if a.words: notes.append(a.words)
        a.answer.send(notes[:])

def notes_site(asks: Channel[Ask]) -> http.Server:
    def ask(words: str) -> list[str]:
        answer = Channel[list[str]](1)
        asks.send(Ask(words, answer))
        return answer.recv()!
    app = App(theme(), secrets.token_bytes(32))
    app.get("/add", lambda ctx: ctx.page("Added", text(", ".join(ask(ctx.query("w"))))))
    app.get("/", lambda ctx: ctx.page("Notes", text(", ".join(ask("")))))
    return app.build(port=0)

asks = Channel[Ask](16)
spawn keeper(asks)
notes_server = notes_site(asks)
serving = threading.Thread(target=notes_server.serve_forever)
serving.start()
for word in ["tea", "milk"]: http.get(notes_server.url + "/add", params={"w": word})
print("tea, milk" in http.get(notes_server.url + "/").text)
notes_server.close()
serving.join()
```
```text
True
```

What it does not do: there is no login, no limit of requests for each visitor and no upload of files. It speaks `http` only, so a real site needs a proxy in front of it that speaks `https`; tell `App` the address of the site with `origin`. The few words of its own ("Menu", the messages of forms) are English. It was tested in Chromium, not in Firefox or Safari. Pages load nothing from other hosts and run no script of your own, because the headers forbid it. Parts of different kinds are written as arguments or as a tuple, `stack(badge("new"), "text")`; a list of them is a compile error.

## `web.app`

The server of a site.

| Name | What it does |
|---|---|
| `App(theme: Theme, secret: list[u8], origin: str = "", language: str = "en", max_body: int = 1048576, compress: bool = True, subdomains: bool = False)` | a site. `secret`: 16 bytes or more, from `secrets.token_bytes(32)`; it signs the forms, so a form that was open when it changes has to be opened again. `origin`: the address as visitors write it, such as `"https://shop.example"`; without it the site answers only to the names of this computer. With an origin of `https` browsers that were there once use only `https` for this name for two years (`Strict-Transport-Security`), with `subdomains` also for every name below it. `language`: of the pages; Arabic, Hebrew and others are laid out from right to left. They are the fields `.theme`, `.secret`, `.origin`, `.language`, `.max_body`, `.compress`, `.subdomains` |
| `App` | `.get(path, handler)`, `.post(path, handler)`: a handler gets a `Ctx` and returns an answer, `{name}` in the path stands for any part; `.form(spec, view, submit)`: shows the form and checks what comes back; the path of the form may have parts such as `{id}`, which are then those of the page that shows it. `submit` returns the path to go to, or `""` to show the form again; `.file(path, disk_path)`: one file, read now. Its ending says what it is: .css .js .svg .png .jpg .jpeg .webp .avif .gif .ico .woff2 .txt .json .csv .xml .pdf .zip .webmanifest .mp4 .mp3; others are sent as a download; `.serve(port: int = 8000, host: str = "127.0.0.1")`: runs the site; `.build(port, host) -> http.Server`: the server, not yet running; `.routes`, `.files` |
| `Ctx` | one request. `.page(title, *parts, about: str = "", status: int = 200)`: the answer, a complete page; `.redirect(path)`: only to a path of this site; `.query(name, default="")`, `.param(name)`: from the address; `.data()`: the fields that were posted; `.state(form)`: an empty form; `.req`: the request of the module [http](#http); `.site`, `.visitor`, `.fresh`, `.token`: for the package itself |

## `web.ui`

Components. Each returns a part of a page, and takes texts and other parts. `id` is a name that you choose, unique in the page; `tone`, `size`, `look` and `side` are values of [web.core](#webcore).

| Name | What it does |
|---|---|
| `box(*parts, pad=4, tone=Tone.PLAIN)`, `stack(*parts, gap=3)`, `row(*parts, gap=3, top=False, spread=False)`, `grid(*parts, cols=3, gap=4)` | arrange parts: with space around them, one below the other, side by side, in columns (fewer on small screens) |
| `section(*parts, title="", id="", width=Size.L)`, `content(*parts)`, `split(side, main)` | a part of the page with a title (`id`: a link to `"#id"` leads there); the main part; a bar at the side with the main part |
| `heading(*parts, level=2)`, `text(*parts, tone=Tone.PLAIN, size=Size.M)`, `code(s)`, `kbd(s)`, `link(label, href, current=False)` | writing |
| `button(label, href="", look=Look.SOLID, tone=Tone.BRAND, size=Size.M, icon="", opens="")`, `copy_button(value, label="Copy")` | `href`: where it leads; `opens`: the `id` of a dialog, drawer or search that it opens (a menu and a popover have a button of their own); without both it sends the form around it |
| `image(src, alt, width, height, lazy=True)`, `avatar(name, src="", size=Size.M)` | a picture; the picture of a person, or the first letters of the name. `src` is the path of a file of this site (`App.file`): the policy of the pages allows no others, and the words `alt` stand in the place of one |
| `Nav(label, href, icon="")` | one entry of a navigation: `.label`, `.href`, `.icon` |
| `navbar(brand, links=[], actions=None, sticky=True, here="")`, `sidebar(brand, links, here="")`, `tabs(links, here="")`, `breadcrumbs(links)`, `pagination(page, pages, base)`, `footer(*parts)` | navigation; `here` is the path of the page that is shown |
| `hero(title, lead, *actions, eyebrow=None, art=None)`, `feature(icon, title, body, level=3)`, `price(name, amount, period, perks, action, best=False, level=3)`, `quote(words, who, role="")`, `logos(*parts)`, `cta(title, action, lead="")` | parts of a front page |
| `card(*parts, title="", note="", level=3)`, `stat(label, value, change="", trend=[], good=Side.UP)`, `badge(label, tone=Tone.PLAIN)`, `empty_state(title, body, action=None, level=3)` | cards and numbers; `good` says which direction of a change is good; `level`: of the title among the headings of the page (2 when no `h2` stands above it), it looks the same |
| `alert(*parts, tone=Tone.SOFT, title="")`, `toast(message, tone=Tone.GOOD, seconds=5)`, `progress(value, label, max=100.0)`, `spinner(label)`, `skeleton(lines=3)` | messages and waiting |
| `dialog(id, title, *parts, size=Size.M)`, `drawer(id, title, *parts, side=Side.END)`, `menu(id, label, links)`, `popover(id, label, *parts)`, `tooltip(part, tip)`, `command(id, links, placeholder="Search")` | what opens over the page; `command` is a search through links |
| `fold(title, *parts, open=False, group="")`, `accordion(*folds)`, `carousel(*slides, label)` | parts that fold, of a `group` one at a time; slides |

## `web.forms`

One description of a form makes the page and the checks on the server.

| Name | What it does |
|---|---|
| `Kind` | `.TEXT`, `.EMAIL`, `.PASSWORD`, `.NUMBER`, `.DATE`, `.AREA`, `.SELECT`, `.RADIOS`, `.CHECKBOX`, `.SWITCH`, `.RANGE` |
| `Field(name, label, kind=Kind.TEXT, required=True, low=0, high=200, options=[], hint="", auto="")` | `.name`, `.label`, `.kind`, `.required`, `.options`, `.hint`; `.low` and `.high` limit the length of a text, or a number (`NUMBER` and `RANGE` are whole numbers; without `high=` a number above 200 is refused, such as a year); `.auto` tells a password manager what to fill in |
| `Form(action, fields, submit="Send")` | `.action`: the path that it is sent to; `.fields`; `.submit`: the words on the button; `.get(name)`: one field |
| `State` | what was typed, and what is wrong with it. `.get(name) -> str`, `.ok() -> bool`, `.fail(name, message)`: for checks of your own, above the form when `name` is not one of its fields; `.values`, `.errors`, `.token`, `.action` (where the form goes, when its path has parts such as `{id}`) |
| `form(spec, state, *parts)`, `field(spec, state, name)` | the whole form as a part of a page; one field of it, to arrange them yourself |
| `validate(spec, data) -> State`, `check(spec)` | checks what was sent; raises `ValueError` when the form itself is wrong. `App.form` does both |
| `filled(action, params) -> str` | the path with the parts such as `{id}` filled in, `""` when `params` lacks one. `App.form` does it with those of the page |
| `post_button(ctx, label, action, look=Look.SOFT)`, `theme_toggle(ctx)` | a button that posts; the one between light and dark |

```python
from web.forms import Form, Field, Kind, validate
spec = Form("/signup", [Field("name", "Your name", low=2, high=60), Field("email", "Email", Kind.EMAIL), Field("plan", "Plan", Kind.SELECT, options=["Free", "Team"])])
st = validate(spec, {"name": "Lina", "email": "lina at example", "plan": "Gold"})
print(st.ok(), sorted(st.errors))
```
```text
False ['email', 'plan']
```

## `web.data`

| Name | What it does |
|---|---|
| `table(head, rows, caption="")` | a table of texts, up to 1,000 rows |
| `data_table(ctx, head, rows, size=25, caption="", key="")` | a table of any length that the visitor can sort, `size` rows on a page (at most 1,000). The server does both, from `sort`, `dir` and `page` in the address of the page; with a `key` these names begin with it, for a second table in the page or when the program uses one of the names itself |
| `cell(value)`, `num(value, shown="")`, `mark(part, key="")` | the cells of a `data_table`: a text, a number (`shown`: how it is written), a part of a page that is sorted by `key` |
| `Cell` | what they return: `.kind`, `.text`, `.number`, `.part` |

## `web.charts`

Charts as SVG, drawn on the server. For screen readers `bars` and `lines` come with a table, and the numbers of the other two stand in their names. A chart without values is an empty one; up to 1,000 values, and `nan` is a `ValueError`.

| Name | What it does |
|---|---|
| `bars(labels, values, unit="", colour=1)` | one bar for each label; `colour`: 1 to 6 |
| `lines(labels, series: dict[str, list[float]], unit="", area=False)` | up to six lines |
| `donut(labels, values, unit="")` | parts of a whole |
| `sparkline(values, colour=1, label="Trend")` | a small line without axes |

## `web.motion`

Movement without a script, except for the three effects of the pointer. Visitors who ask their system for less movement see the page without it.

| Name | What it does |
|---|---|
| `enter(part, side=Side.UP, delay=0)`, `reveal(part, side=Side.UP, delay=0)`, `stagger(*parts, cols=3, gap=4)` | when the page opens; when the part comes into view; a grid whose parts come one after the other |
| `parallax(part, depth=2)`, `scroll_progress(tone=Tone.BRAND)` | while scrolling |
| `lift(part)`, `shine(part)`, `border_beam(part)`, `draw(part)` | rises under the pointer; a light runs over it; a light runs around it; the lines of an icon are drawn |
| `shared(part, slot=1)` | the same part in two pages moves from its place in the one to its place in the other: with `theme(transitions=True)`. Not finished: Chromium breaks the movement off on some pages |
| `marquee(*parts, speed=Size.M, reverse=False)` | a band that runs |
| `gradient_text(s)`, `blur_words(s)`, `typewriter(s)`, `ticker(value, prefix="", suffix="")` | texts and numbers |
| `spotlight(part)`, `tilt(part)`, `magnetic(part)` | follow the pointer, with the script of the package |

## `web.theme`

| Name | What it does |
|---|---|
| `theme(brand="#1f6f5c", accent="#c4701a", radius=12, font=Font.SYSTEM, mode=Mode.AUTO, stiffness=170.0, damping=18.0, light={}, dark={}, unsafe_css="", transitions=False) -> Theme` | the look of the whole site. `light` and `dark` replace single colours (`bg`, `card`, `ink`, `soft`, `line`, `brand`, `accent`, `good`, `warn`, `bad`, `c1` to `c6`); `stiffness` and `damping` are those of the springs. Raises `ValueError` when a text would be hard to read |
| `Font`, `Mode` | `.SYSTEM`, `.SERIF`, `.MONO`, `.ROUNDED`; `.AUTO` (what the visitor's system says), `.LIGHT`, `.DARK` |
| `Theme` | `.light`, `.dark`, `.radius`, `.font`, `.mode`, `.ease`, `.ms`, `.extra`, `.transitions` |
| `stylesheet(t: Theme) -> str` | the CSS; `App` sends it |
| `contrast(a: str, b: str) -> float`, `luminance(colour: str) -> float` | how well two colours read on each other (1 to 21, as in WCAG), and how bright one is |

## `web.icons`

| Name | What it does |
|---|---|
| `icon(name, size=20, line=1.8, label="")` | an icon; with a `label` a screen reader reads it |
| `names() -> list[str]`, `paths(name) -> list[str]` | all icons; the lines of one |

## `web.core`

What a page is made of, for components of your own.

| Name | What it does |
|---|---|
| `Html`, `Attrs` | a part of a page; attributes of one. `.markup` |
| `Tone`, `Size`, `Look`, `Side` | `.PLAIN`, `.BRAND`, `.GOOD`, `.WARN`, `.BAD`, `.SOFT`; `.S`, `.M`, `.L`, `.XL`; `.SOLID`, `.SOFT`, `.GHOST`; `.UP`, `.DOWN`, `.START`, `.END` (the start is on the right in Arabic) |
| `el(tag, cls, inner: Html, attrs: Attrs = ...)`, `attr(name, value) -> Attrs`, `classes(*names)`, `node(x)`, `render(x) -> str` | an element; an attribute, escaped (several are put together with `+`; an address that would run a script becomes `"#"`; names that run one, such as `onclick`, and `style` are a `ValueError`); names of classes; anything as a part: a text is escaped, a list or tuple is put together, `None` is nothing |
| `unsafe_trust_html(markup)` | markup that you wrote yourself. Never give it anything that came from a visitor |
| `anchor(id)`, `step(value, low, high, what)`, `tone_name(t)`, `size_name(s)`, `look_name(l)`, `side_name(s)` | check a name or a number, and the words for the classes |

```python
from web.core import el, attr, node, render
def pill(words: str, hint: str): return el("span", "pill", node(words), attr("title", hint))
print(render(pill("5 < 6", 'say "hi"')))
```
```text
<span class="pill" title="say &quot;hi&quot;">5 &lt; 6</span>
```

## `web.secure`

What keeps a page safe. The components and `App` use it already; it is useful for a server without them, too.

| Name | What it does |
|---|---|
| `escape(s)` | a text for HTML |
| `safe_url(url, schemes=...)`, `local_path(url)` | the address, or `"#"` when it could run a script; the path when it stays on this site, or `"/"`. A space becomes `%20` |
| `safe_css(value)`, `hex_color(s)`, `json_for_script(value)` | a value for a style, or `""`; a colour, or `ValueError`; a value as JSON that can stand inside a script |
| `security_headers(extra={}, https=False, frames=False, script="'self'", subdomains=False) -> dict[str, str]` | the headers of a page |
| `cookies(header) -> dict[str, str]`, `cookie(name, value, seconds=0, script=False, secure=True, same_site="Lax") -> str` | reads the header `Cookie`; the text of `Set-Cookie` |
| `new_token() -> str`, `form_token(secret, visitor) -> str`, `token_ok(secret, visitor, token) -> bool` | tokens against forged forms |
| `refused(secret, visitor, token, site="", origin="", own="") -> str` | why a POST must not be taken, or `""` |

## `web.spring`

| Name | What it does |
|---|---|
| `spring(stiffness=170.0, damping=26.0, mass=1.0, points=40) -> (str, int)` | the movement of a spring as a CSS easing (`linear(...)`), and how many milliseconds it takes |

