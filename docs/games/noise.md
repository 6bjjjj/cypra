# noise: smooth random functions

Names and results of the Python package `noise`, and the same for whole grids at once.

```python
import noise

print(noise.snoise2(0.5, 0.7), noise.pnoise3(3.14, 42, 7, octaves=2))
xs = noise.positions(0.0, 0.01, 256)                      # 0, 0.01, 0.02 ...
heights = noise.snoise2_grid(xs, xs, octaves=4)           # heights[i * 256 + j] is snoise2(xs[i], xs[j], octaves=4)
world = noise.Generator(seed=42)                          # another landscape for each seed
ys = noise.positions(-1.0, 0.02, 384)
rock = world.snoise3_grid(xs[:16], xs[:16], ys)           # a column of 16 x 16 x 384: rock[(i * 16 + j) * 384 + k]
print(len(heights), len(rock), float(heights[257]) == noise.snoise2(xs[1], xs[1], octaves=4))
```

* **One number**: `pnoise1 pnoise2 pnoise3` (Perlin's improved gradient noise, 0 at whole numbers), `snoise2 snoise3 snoise4` (simplex noise), with
  `octaves=1, persistence=0.5, lacunarity=2.0`; pnoise has `repeatx=1024 ...` and `base`, `snoise2` has `repeatx repeaty base`.
* **Many numbers**: `snoise2_grid pnoise2_grid snoise3_grid pnoise3_grid` for all combinations of positions along the axes, the last axis runs fastest;
  `snoise2_points pnoise2_points snoise3_points pnoise3_points` for lists of coordinates (bent and twisted space). `out=` and `at=` write into a list that is there.
* **Generator(seed)** has all these functions as methods. It can be passed to threads.

The numbers are the same bits for single calls and grids, on every processor and number of cores (arithmetic of f32 in a fixed order), so a world is the
same everywhere. The functions work inside `parallel for` and `spawn`; big grids use all cores by themselves.

Speed, one core, nanoseconds per number (measured on a loaded machine; C++ is the loop of the original package, gcc -O3):

| | C++ | Cypra, single call | Cypra, grid (AVX-512) | grid (AVX2) |
|---|---|---|---|---|
| snoise2 | 26 | 26 | 3.4 | 8.0 |
| snoise3 | 39 | 41 | 7.1 | 15.6 |
| pnoise3 | 26 | 37 | 6.4 | 15.7 |

On all 24 threads `snoise2_grid` makes 3.4 billion numbers per second (each octave counted).
