# Cypra on the graphics card: `@gpu`, `@vertex`, `@fragment` and the module `gpu`

*For programmers first; "Reasons" and "How it works" are for those who change the compiler. Numbers marked [m] were measured on a Radeon 890M, the
graphics unit of a Ryzen AI 9 HX 370, with the driver of December 2026.*

## 1. A loop for the card

```python
import gpu

@gpu
def heat(old: gpu.Array2[f32], new: gpu.Array2[f32], k: f32):
    h, w = old.shape
    parallel for y in range(1, h - 1):
        for x in range(1, w - 1):
            new[y, x] = old[y, x] + k * (old[y - 1, x] + old[y + 1, x] + old[y, x - 1] + old[y, x + 1] - 4 * old[y, x])

a, b = gpu.zeros((1024, 1024)), gpu.zeros((1024, 1024))
a[512, 512] = 1000
for step in range(1000):
    heat(a, b, 0.2)
    a, b = b, a
print(a[512, 512], a.sum())
```

`@gpu` marks an ordinary function. **Its `parallel for` loops run on the graphics card**; everything around them runs on the processor as always. There is no second
language, no text of a shader, no kernel to declare and no type to repeat. Without a card, or with `CYPRA_GPU=0` in the environment, the same function runs on all cores
of the processor and gives the same results, so a program can be tested and debugged there.

## 2. What a loop may contain

* **Nested loops.** Up to three loops that stand directly in one another (`parallel for y ...: for x ...:`) become one large loop when their iterations are independent. The compiler finds that out.
* **Bodies**: all number types, `bool`, tuples, `struct`s with methods and operators, enums without payload, optionals, `if`, `match`, `for`, `while`, `break`, `continue`, small lists with a fixed length
  (`stack = [0] * 32`), calls of other Cypra functions, templates and lambdas, `math`, the vectors and matrices of `glm`, `assert`, and `raise` with a fixed text.
  Not possible: text, dicts, sets, objects of classes, lists that grow, recursion, files. Each of these is a compile error that says what to do instead.
* **Results of the whole loop**: `total += x`, `best = min(best, x)`, also `max * & | ^`.
* **Adding to one element from several iterations**: `hist[k] += 1` (also `& | ^`, and `most[k] = max(most[k], x)`). `gpu.fetch_add(count, 0, 1)` adds and returns the old number: a place in a list for each.
* **Methods** can be `@gpu` functions, too, and the arrays can belong to objects: `self.spots[i]`.
* **Random numbers**: `rng = gpu.Random(seed, i)`, then `rng.random()`, `rng.uniform(a, b)`, `rng.integers(a, b)`, `rng.normal()`. They depend only on seed and number, so card and processor make the same ones.
* **f32 functions**: `gpu.sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `exp`, `log`, `log2`, `pow`, `sqrt`, `tanh`, `floor` stay in `f32` when their argument is one.

Two iterations must not touch the same element if one of them writes it. The compiler proves it, also for `out[y * w + x]`, blocks such as `for i in range(b * 256, b * 256 + 256)` and numbers from `fetch_add`.
Conditions that depend on the numbers of the program (`w >= x`) are tested before the loop starts; if they do not hold, the loop runs on the processor, one iteration after the other.
What cannot be proven, for example a permutation, needs `@gpu(races=True)`.

An ordinary `parallel for`, outside of these functions, runs on the processor and follows the rules of lists. It may write `a[i]` or `a[y, x]` when its variable is one of the indices, and read
elements of that array only with the variable at the same place; anything else is a compile error. When two arrays have the same memory, or the loop begins below 0, it runs in order and says so.

### Arrays

An array is memory that **both sides see**. Calls copy nothing and do not wait; ordinary code that looks at an element waits until the card is done with it.

```python
a = gpu.array(points)                   # from a list, a list of rows or a numpy array; numbers or structs of numbers
a = gpu.array(xs, f32)                  # with conversion
v = gpu.zeros(1000)                     # zeros, ones, full, empty, arange, zeros_like; f32 is the default type
m = gpu.zeros((480, 640), u32)          # up to three dimensions: m[y, x]
v[3] += 1;  print(v[-1], v.tolist(), m.shape, len(v), v.size)
v.sum(), v.min(), v.max(), v.mean(), v.copy(), v.fill(0), v.reshape((10, 100)), v.ravel(), v.set(xs)
v * 2 + w,  -v,  v += w,  gpu.sqrt(v),  gpu.map(lambda x: x * x + 1, v),  gpu.cumsum(v),  a @ b
```

**An expression of whole arrays is one loop.** `y = a * x + b * z - c`, `((p - q) * (p - q)).sum()`, `gpu.exp(-(x * x)) * w` and `x += v * dt` do not make an array for every operation: the compiler writes the loop that you would write, with all operations in it
(`parallel for i in range(len(y)): y[i] = a * x[i] + b * z[i] - c`), so the card reads and writes the memory once. It covers `+ - * / %`, `** 2`, `-a`, `abs`, the functions of this module, `gpu.map` and `gpu.map2` with functions that only calculate, and at the end
`sum`, `mean`, `min`, `max`, `a @ b` of two rows, or `+= -= *= /=`; up to six different arrays, larger expressions become a few loops. An array that only the next statement uses (`d = p - q`, then `return (d * d).sum()`) counts as a part of it.

* The results are those of the written loop, to the last bit. So a product and a sum in one expression may be rounded once on the card, as `a * b + c` in every loop there is; with `t = a * x` used later, too, and then `y = t + b`, they are two loops and rounded twice. On the processor nothing is
  rounded once, and there the results are the same as with one operation after the other. `a ** 2` is `a * a`.
* Shapes are tested before the loop in the order of the operations, operands are evaluated once and in order, and in `x += x * y` every element is calculated from the old ones.
* It stays with one loop for every operation where the difference could be seen: operands that may do or raise something after an operation that may raise, operations with different errors (`a / b + c ** 0.5`), `x += a / b` with arrays (an error must leave `x` as it was; `a / 2` and `a / k` are fine), arrays of structs, functions with
  effects. `cypra check --explain` says what became one loop and why something did not; `CYPRA_GPU_CHAIN=off` in the environment of the compiler turns it off, `CYPRA_GPU_CHAIN=show` prints the loops.

As parameters they are written `gpu.Array[f32]`, `gpu.Array2[f32]`, `gpu.Array3[f32]`.

A plain `list` can be handed to an `@gpu` function as well. It is copied to the card before the first loop that uses it, and comes back when the function ends or ordinary code in it looks at the list. That is right for
one big calculation; for many small steps use arrays.

`gpu.available()`, `gpu.name()`, `gpu.reason()` (why there is no card), `gpu.use(False)` (processor from now on), `gpu.sync()` (wait for everything).

### What is different on the card

| | processor | card |
|---|---|---|
| `int` | 64 bits, overflow raises | the same. Where the compiler can prove that 32 bits are enough, it uses the fast instructions |
| `f32` | | the same up to the last digits: `a * b + c` may be rounded once, a division may be off by one unit, `sin` and the like have about 6 digits |
| `float` | 64 bits | correct, but about 35 times slower than `f32` [m]. In inner loops it needs `@gpu(f64=True)`; reading, writing and converting it is always allowed |
| `s = 0.0` inside of the loop | a `float` | a plain number has no type of its own yet: `s` becomes an `f32` when it is calculated with, or stored as, an `f32`, and a `float` otherwise (NumPy does the same). Every variable by itself, also in `a = b = 0.0`. What is written down counts: `s: float = 0.0` and `s = f64(0)` have 64 bits. A number that has 64 bits never becomes an `f32` without `f32(x)`: that is an error. A sum over all iterations (`s = 0.0` before the loop) keeps 64 bits. The processor calculates with the same types |
| wrong index, division by zero, overflow, `raise`, `assert` | exception, the loop ends | nothing outside of a list is ever touched. The other iterations go on, and the exception comes, with its place in the program, when the processor next waits for the card: at the end of a function with lists or results, otherwise at the next look at an array, at the next `@gpu` call or in `gpu.sync()` |
| order of the iterations | several chunks | none |
| a loop without end | runs for ever | `RuntimeError` after one second |

## 3. Drawing

`@vertex` and `@fragment` functions are the two steps of drawing triangles: the first one places the corners, the second one gives every pixel its color. They work together with the module `moderngl`.

```python
import gpu, moderngl
from glm import vec2, vec3, vec4, mat4, dot, normalize

struct Corner:                      # one corner of a triangle, as it lies in the buffer
    pos: vec3
    normal: vec3
    uv: vec2
struct Varying:                     # goes from the corners to the pixels; in between the numbers change evenly
    position: vec4                  # the place on the screen
    normal: vec3
    uv: vec2

@vertex
def scene(c: Corner, camera: mat4) -> Varying:
    return Varying(camera * vec4(c.pos, 1), c.normal, c.uv)

@fragment
def lit(v: Varying, tex: gpu.Texture, sun: vec3) -> vec4:
    color = tex.sample(v.uv)
    if color.a < 0.5: gpu.discard()
    return vec4(color.xyz * max(dot(normalize(v.normal), sun), 0.2), 1)

ctx = moderngl.create_context()
prog = gpu.program(ctx, scene, lit)
prog["camera"], prog["sun"], prog["tex"] = camera, vec3(0, 1, 0), 0
mesh = gpu.mesh(ctx, prog, corners, index)      # a list or gpu.Array of Corner, and a list of u32
mesh.render()
```

* The first parameter is what comes from the step before: the fields of a struct. For a `@vertex` function they are the attributes and have the names of the fields; `gpu.layout(corners)` gives the format
  string of `moderngl` for such a struct, so nobody has to count bytes. A single vector (`def screen(corner: vec2)`) is an attribute with the name of the parameter.
* **All other parameters are uniforms** with their own names (all of them if they stand after a `*`): numbers, vectors, matrices, structs (`prog["sun.color"]`), and pictures (`gpu.Texture`, `TextureArray`, `Texture3D`, `TextureCube`, `ShadowMap`).
  `list[T]` and `gpu.Array[T]` are storage buffers: number 0, 1, ... in a `@vertex` function and 8, 9, ... in a `@fragment` function; `a.bind(8)` puts an array there.
* The struct that a `@vertex` function returns needs the field `position`. Whole numbers in it are taken from one corner, they do not change in between. In the `@fragment` function `position` is the place of the pixel.
* A `@fragment` function returns a color, or a struct with one field for each picture that is drawn into; a field `depth` changes the depth.
* `gpu.vertex_id()`, `instance_id()`, `draw_id()`; `gpu.discard()`, `pixel()`, `front_facing()`, `dfdx`, `dfdy`, `fwidth`.
* `gpu.program` compares both functions **when the program is compiled**: a missing field, another type or two uniforms with one name are errors with their place, not a black screen.
* `float` has 32 bits in these functions. A wrong index or a division by zero cannot raise an exception there: the pixel becomes magenta.
* They are ordinary functions, too: `lit(Varying(...), gpu.Texture(pixels, w, h), sun)` calculates one pixel on the processor, which is how `tests/std/test_gpu_draw.cyp` compares both sides pixel by pixel.
* `gpu.glsl(f)` is the text of a function in GLSL, for `ctx.program(vertex_shader=..., fragment_shader=...)` or for reading.

An array that an `@gpu` function fills can be drawn at once: `gpu.mesh(ctx, prog, array)` uses the same memory. `a.glo` is its number in OpenGL, for `ctx.external_buffer(a.glo, a.nbytes)` or `texture.write(...)` with it.

## 4. Speed

Best times in milliseconds; the same functions on the card, on one core and on all 24 threads, and in C++ (`g++ -O3 -march=native`, and with OpenMP). `bench/gpu` has the programs. [m]

| loop | card | Cypra, all cores | C++, all cores | Cypra, one core | C++, one core |
|---|---|---|---|---|---|
| mandelbrot, 1920 x 1080, 1000 rounds | 4.03 | 153 | 155 | 2140 | 1815 |
| n-body, 16,384 bodies | 5.40 | 167 | 77.8 | 1398 | 567 |
| product of 1024 x 1024 matrices | 20.1 (`a @ b`: 8.6) | 647 | 9.96 | 5475 | 55.0 |
| blur 5 x 5 of 4096 x 4096 numbers | 4.30 | 6.87 | 3.90 | 36.6 | 22.6 |
| game of life, 4096 x 4096 bytes, one step | 3.30 | 12.3 | 6.26 | 89.5 | 56.8 |
| 1,000,000 particles, 4 suns, one step | 0.58 | 2.17 | 1.79 | 14.2 | 11.2 |

The smallest of three runs, with the way to the card and the wait for it, on a machine that was busy with other work: compare the columns, not the last digits. The C++ product uses the order of loops that suits a processor; Cypra runs the same three loops everywhere.
Against shaders written by hand in GLSL, measured in turns, mandelbrot was 7 % faster, blur 3 % slower, and the product 1 % slower in one test and 15 % in another.

**The way between processor and card**, against C++ that calls OpenGL 4.5 directly (`bench/gpu/calls.cyp` and `calls.cpp`, run in turns, the smallest time of three runs, Radeon 890M, Windows). [m]

| one operation | Cypra | C++ |
|---|---|---|
| start of a loop (100 in a row, then one wait) | 4.77 µs | 4.48 µs |
| start and wait | 120 µs | 114 µs |
| start and read one number | 111 µs | 119 µs |
| sum of 4096 numbers | 113 µs | 121 µs |
| 4 MB into a new array | 94 µs | 116 µs |
| 4 MB out into a new list | 142 µs | 1271 µs |
| 4 MB out into the same list (`a.read_into(xs)`) | 94 µs | 398 µs |
| draw | 313 ns | 382 ns |
| draw with a new colour | 450 ns | 467 ns |
| draw with another vertex array | 645 ns | 710 ns |
| 64 bytes into a buffer | 2.86 µs | 2.86 µs |
| 64 bytes into a stream buffer | 157 ns | 145 ns |
| picture of 256 x 256 | 27.0 µs | 33.9 µs |
| 64 x 64 pixels back | 122 µs | 165 µs |

Differences below a tenth are noise: a second column of Cypra in the same run was up to 10 % faster or slower. The two rows with 4 MB "out" are large because the C++ program asks the driver for a copy (`glGetNamedBufferSubData`), as most programs do, while an array here lies in memory that both sides see.
What makes it quick: buffers of arrays that are gone are used again, nothing is bound that is bound already, new memory is not cleared when it is filled at once, and work is handed over by time and not after every start.

What to know:

* **Waiting costs more than working.** Handing a loop to the card costs 0.5 µs of the program and about 3 µs of the card, waiting for its result 0.1 to 0.2 ms (the way through Windows and back). A loop that takes less than that on the processor runs there by itself, unless its data are on the card or something is drawn
  with them (see "Every card").
* **Reading memory is what limits simple loops.** On a graphics unit inside of a processor both share the memory, so a copy or a simple blur is not faster there. The card wins when it calculates: ten operations or more for every number that is read. The product of matrices in the
  table is an example: the plain loop reads two numbers for every multiplication; `a @ b` makes squares of 4 x 4 numbers and reads one number for two multiplications.
* The first call of a loop translates it (10 to 30 ms); the result is kept in the cache folder, so that the next run of the program needs 0.2 ms.
* Lists of constants (`weights = [1, 4, 6, 4, 1]`) become a part of the program for the card.

Settings for looking at things, all in the environment: `CYPRA_GPU=0` no card, `CYPRA_GPU=1` every loop on the card, and an error instead of the silent way to the processor, `CYPRA_GPU_PROFILE=1` a table with the time of every loop at the end and the reason of those that ran on the processor, `CYPRA_GPU_SHOW=1` (for the compiler) the texts of the shaders and
the conditions that are tested, `CYPRA_GPU_LIMITS` (see `std/gpucard.h`), `CYPRA_GPU_CAREFUL=1` and `CYPRA_GPU_NO_CACHE=1` for tests.

### Every card

There is nothing to choose and nothing to set. `cypra info` (in a program `gpu.describe()`) shows in one line what was recognised, `gpu.reason()` why loops do not run on the card. Nothing goes by the name of a card:

| what differs | how it is recognised | what happens |
|---|---|---|
| laptop with two cards | | the program asks for the fast one: on Windows by two names in the program that the drivers of NVIDIA and AMD look for (every program with `gpu`, `moderngl` or `pygame` has them), on Linux by `DRI_PRIME` and `__NV_PRIME_RENDER_OFFLOAD`, unless they are set already |
| where the memory is | the card reads 8 MB of both kinds; its own is more than twice as fast | arrays have a twin on the card, and only what changed is copied |
| the card is slower than the processor, or a program plays it (Mesa's llvmpipe) | the same small calculation on both sides | all loops run on the processor |
| the way there takes longer than the work | the time of an empty start, the operations in the loop, the number of iterations, the bytes of lists | the loop runs on the processor, as long as its data are there. This depends on sizes and on where the newest numbers are, never on the clock: a program takes the same way every time |
| size of a work group | 64, or 128 or 256 where that reads memory at least a quarter faster | |
| memory that the threads of a group share | the driver tells how much (OpenGL promises 32 KB) and how large a group can be | a `parallel for` inside of a `parallel for` gets a group of 256 threads for every outer iteration when its lists fit in; otherwise every iteration stays with one thread. Running sums need it, too, and are 70 times quicker with it on a Radeon 890M |
| products of matrices | the first product of more than 2 MB is calculated both ways once, for some sizes | larger ones with groups that share the numbers they fetch, smaller ones by squares of 4 x 4 numbers. Both give the same bits |
| `hist[k] += 1` in a short list (up to 1024 elements) | adding to 256 counters is timed both ways | groups add in their own memory first, where that is at least a fifth quicker |
| how to wait | sleeping and asking again and again are both timed | the shorter one |
| no 64-bit whole numbers, no 64-bit floats | the driver tells | loops that need them run on the processor. Fewer do than one would think: `i32`, `f32`, and `int` where the range is known stay with 32 bits |
| few storage buffers, a small largest buffer, few numbers for a program | the driver tells | a loop that needs more runs on the processor |
| OpenGL 4.3 without buffer storage (4.4) | the driver tells | the numbers are copied there and back. Loops of which nobody knows how long they take run on the processor, because such a card cannot be told to stop |
| older than OpenGL 4.3, no driver | the driver tells | everything runs on the processor |
| the driver does not accept a shader | | that loop runs on the processor |
| the card is reset or taken away | the driver tells, or it does not answer for ten seconds | one `RuntimeError`, because what it had not finished is lost; after that everything runs on the processor |

Which cards that are:

| card | how it is used | tried |
|---|---|---|
| NVIDIA since 2014 (Maxwell and later) | CUDA, when its driver is there: all ways of the table in "How it works" | T4 and L4 |
| NVIDIA without CUDA, or older | OpenGL 4.3, as the cards below | no |
| AMD, inside of a processor | OpenGL. Groups share memory for nested loops, products and running sums, and collect what they add to short lists | Radeon 890M on Windows |
| AMD with memory of its own | the same; arrays have a twin on the card | only played: the 890M with the limit `own` |
| Intel, inside of a processor or Arc | the same, with what its driver tells | no |
| Mesa's software card (llvmpipe) | it is slower than the processor that plays it, so loops run on the processor | on Linux |
| none, or OpenGL before 4.3 | the processor, with all its cores | yes |

Still only on NVIDIA's cards with CUDA: neighbours that share what they read (blurs, cells), sparse rows that a group shares evenly, several rounds of a cellular automaton in one start, and running sums in one pass, for which one group has to wait for another: OpenGL does not promise that this waiting
comes to an end, so the others take two passes.

What does not work, and why: **Apple's computers**, because their OpenGL has no loops for the card at all; that needs Metal, and the language on macOS first. **Vulkan** is not used. It would add what OpenGL does not have: a promise in which order groups go on, instructions of the newest cards for products of matrices, several
starts at the same time, and cards whose maker has no good OpenGL driver. It is not needed for any of the cards in the table.

The measurement takes about a tenth of a second when a program uses a card for the first time. The result is kept in the cache folder (`gpu/*.card`) for this card, this version of its driver and this number of threads.

Tried so far: AMD Radeon 890M on Windows (all tests, also with a twin in its memory, without shared memory and as OpenGL 3.3; three measurements gave 1049 to 1050 billion operations per second and 75 to 76 GB/s each time), and on Linux Mesa's software card, which also played the parts in the table: OpenGL 4.5, 4.4, 4.3, 4.2, 4.1 and 3.3, without 64-bit numbers, with memory of its own, without shared memory, with small limits. With CUDA also NVIDIA's T4 and L4. **Not tried on a real card: Intel, AMD cards with
memory of their own, NVIDIA with OpenGL.** What the software card has found: `%` of negative numbers and the last word of a list of bytes were only right on AMD's driver by its good will, and the least number `// -1` was no error on the card.
`tests/cards.py` runs all of these parts, `tests/gpu_fuzz.py` random loops on the card and on the processor. `cypra check --explain` says for every loop what it needs of a card.

## 5. Reasons

**Loops, not kernels.** CUDA, HLSL and Metal ask for a function per thread, a description of the parameters and code for the start; numba and taichi let Python programmers write loops, but taichi's functions are a language of their own, and numba does not check the
types before the program runs. In Cypra the parallel loop exists already, with rules against races that the compiler proves. The card is one more place where it can run. So a loop is debugged on the processor, with exceptions at once, and its tests are ordinary tests.

**Races are errors on the card, too.** The commonest mistake in shaders is reading an element that a neighbour is writing (a blur in place). Other languages accept it and give different pictures on every card. The proof is stronger here than for loops on the processor, because writing
`out[y * w + x]` is the normal case: the compiler calculates with sums of products of the loop variables and of values that do not change in the loop.

**One memory.** Graphics units inside of a processor read its memory at full speed (65 GB/s for both kinds of buffers [m]), and the caches of the processor work on it if the driver is asked for the right kind. So an array is one piece of memory with two readers. For cards with memory of their own
the same type keeps two copies and knows which one is newer; programs do not see a difference. Which kind a card is, is measured.

**Checks without branches.** Testing every index and divisor in the obvious way makes an n-body loop 1.6 to 2.5 times slower [m], because the card must then serve threads that go different ways. The same tests as arithmetic (use a harmless element, keep the number of the wrong place in a register, report it at the end)
cost next to nothing, and most of them disappear: what the compiler can derive from the bounds of the loops is tested once, before the loop starts. So the checks are always on, and there is no unsafe mode.

**`int` keeps its meaning.** Other systems make `int` 32 bits wide and let it wrap silently. Here the compiler finds the range of every whole number, from the types, the bounds of loops, `%`, `&` and comparisons, and takes 32-bit instructions where they give the same result. A counter with 64 bits makes the mandelbrot loop
2.2 times slower [m], so this matters. `(y + h - 1) % h` needs no division, because the prover sees that the number is less than `2 * h`.

**`float` needs a word.** Consumer cards calculate 64-bit floats 16 to 64 times slower than 32-bit ones. A literal such as `0.5` adapts to `f32`, but `i / n` and `math.sin(x)` give a `float`. One of these in an inner loop would make the function slower than on the processor, with nobody knowing why. The compiler points at the
expression and says what to write (`f32(i) / f32(n)`, `gpu.sin(x)`). Where the result is stored as `f32` anyway, it calculates with 32 bits by itself.

**Nothing waits without need.** Errors are collected and raised later, reductions are the only results that a call waits for, and arrays remember which start of a loop used them last.

**Long work in pieces.** Windows resets a card that is busy for two seconds, and the picture on the screen stands still before that. A loop whose iterations take long is measured with a few of them first, and then given to the card in pieces of about 40 ms. A loop without end is told to stop after a second.

**Shaders in the language.** A shader in a string has no types that the program could check, its uniforms are found by name when the program runs, and its struct for the vertices is written a second time as a format string. With `@vertex` and `@fragment` all three are checked by the compiler, functions can be shared between the
drawing, the simulation and the processor, and an error message shows a line of the program. The result is still a program of `moderngl`, so that both ways can be mixed.

## 6. How it works

1. The checker treats these functions like any others: templates, inference, methods. `parallel for` accepts two more forms of reductions (`x = min(x, ...)`, `x = max(x, ...)`).
2. `compiler/src/gpu/lower.rs` (and `stage.rs` for drawing) translates the typed body and all functions it calls into a small tree (`kir.rs`) in which everything is explicit: buffers, checks, atomic operations. Structs are taken apart into numbers. Whatever has no translation is an error with its place.
   `tables.rs` finds lists that never change.
3. `analyse.rs` finds the ranges of whole numbers, the loops that can be merged, the indices that need no check and the proof against races; `poly.rs` is the prover. What depends on numbers from outside of the loop is left as a condition for the processor.
4. `glsl.rs` writes GLSL 4.50: one text for numbers from outside that fit into 32 bits and fulfil the conditions, and a careful one for everything else.
5. `cgen/card.rs` writes the C code: `if (card can do it) { conditions, buffers, numbers, start } else { ordinary parallel loop }`. Programs without these decorators compile to exactly the same C code as before.
6. `std/gpu.h`, on top of the shared `glcore.h`, owns programs, memory, waiting, errors and the clock.

The last row of this table holds for the cards of AMD and Intel as well (`blocks.rs`), and `a @ b` and the three loops of the first row have a way of their own there (`_quads` in `std/gpu.cyp`). For the rest, cards of NVIDIA get PTX instead (`ptx.rs`, `std/gpucuda.h`), and there the compiler changes how the work is divided, never what comes out:

| the program says | what the card does |
|---|---|
| three loops that multiply two matrices of `f32`: `s += a[i, k] * b[k, j]`, then `c[i, j] = s` | the way of `a @ b`: a block of threads shares the numbers it fetches. The additions keep their order. Only when the shapes are those of a product and `c` is neither `a` nor `b`; otherwise the loops run as they are written (`check/products.rs`) |
| a loop over rows and columns that reads the numbers around each place: blurs, cells, differences | a thread takes eight rows of its column and reads every number once for all of them, when that saves at least two of five reads (`run_` in `glsl.rs`, `write_run` in `ptx.rs`) |
| `for k in range(start[i], start[i + 1])` in a loop over `i` | the rows of 256 iterations are shared evenly by a block (`gathered` in `glsl.rs`) |
| `y = a * x + b * z - c` with whole arrays | one loop instead of four, on every card (`check/fuse_card.rs`) |
| `parallel for` inside of a `parallel for` | a block of threads for every outer iteration, with memory that it shares (`team.rs`) |

Limits: 16 lists and arrays in one loop; an array has at most 2 GB (loops with arrays that are larger than the largest buffer of the card run on the processor); loops for the card can be started only by the thread that used it first (others run them on the processor); no `print` in loops; pictures can be read by drawing functions, not by `@gpu` loops, which use arrays.
