# zlib and gzip: compression

Both modules are written in Cypra and need no C library (a small header has the checksums and two inner loops). The names are Python's.

```python
import zlib, gzip

data = ("stone " * 1000).encode()
small = zlib.compress(data, 6)                       # levels 0 (none), 1 (fast) ... 9 (smallest)
assert zlib.decompress(small) == data
print(len(data), len(small) < 60, zlib.crc32(data), zlib.adler32(data))

d = zlib.decompressobj()                             # in parts, as they arrive
out = d.decompress(small[:10]) + d.decompress(small[10:])
print(len(out), d.eof)
print(gzip.decompress(gzip.compress(b"hello")).decode())
try: zlib.decompress(small[:-1])
except zlib.error as e: print(e)
```

* `zlib`: `compress(data, level=-1, wbits=15)`, `decompress(data, wbits=15)`, `compressobj(level, method, wbits, memLevel, strategy, zdict)`,
  `decompressobj(wbits, zdict)` with `max_length`, `unconsumed_tail`, `unused_data`, `eof`, `flush`, `copy`; `crc32`, `adler32`, `error`, the constants `Z_...`.
  `wbits`: 15 zlib, -15 raw deflate, 31 gzip, 47 (unpacking) zlib or gzip.
* `gzip`: `compress`, `decompress`, `open(path, "rb" / "wb" / "ab" / "rt" / "wt")`, `GzipFile`, `BadGzipFile`.
* Damaged data raises `zlib.error`, `gzip.BadGzipFile` or `EOFError`, never anything else.
* `compress` gives the same bytes as Python (zlib 1.2 and 1.3), at every level but 0, also in parts, with flushes, dictionaries and strategies.

Speed on one core, against the zlib 1.3.1 inside Python. Compressing 1.5 MB, in milliseconds:

| | Cypra | zlib |
|---|---|---|
| text, level 1 / level 6 | 16 / 57 | 32 / 71 |
| program, level 1 / level 6 | 29 / 118 | 40 / 277 |
| image rows, level 1 / level 6 | 16 / 108 | 45 / 188 |

Unpacking is 1.0 to 3 times as fast as zlib (text 290 MB/s against 245, data of a voxel world 1500 against 550, on a loaded machine), `crc32` runs at
7.5 GB/s (zlib 1.5), `adler32` at 10 GB/s (2.3).
