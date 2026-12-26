# PIL.Image: pictures

`from PIL import Image` has the names of Pillow: opening and saving PNG and BMP, resizing, cutting, pasting, converting.

```python
from PIL import Image

im = Image.new("RGBA", (16, 16), (90, 160, 60, 255))
im.putpixel((3, 4), "#ff8000")
r, g, b, a = im.getpixel((3, 4))
print(im, r, g, b, im.getpixel((0, 0)) == (90, 160, 60, 255))
big = im.resize((64, 64), Image.NEAREST)
data = big.encoded("PNG")                            # the file as bytes; big.save("big.png") writes it
back = Image.open(data)
print(back == big, back.convert("L").getpixel((0, 0)), back.crop((8, 8, 40, 24)).size, len(back.tobytes()))
```
```text
<PIL.Image.Image image mode=RGBA size=16x16> 255 128 0 True
True 128 (32, 16) 16384
```

* **Functions**: `open new frombytes frombuffer fromarray merge blend composite alpha_composite`.
* **Image**: `size width height mode format info palette`; `getpixel putpixel load getdata putdata tobytes`; `crop paste alpha_composite split getchannel putalpha`;
  `convert point transpose rotate transform resize thumbnail copy`; `getbbox getextrema histogram`; `save encoded`.
* **Modes**: `1 L LA P RGB RGBA` and `I;16` (gray with 16 bits, for height maps). Colours are numbers, tuples, names or `"#rrggbb"`.
* **PNG**: all kinds are read (1 to 16 bits, palettes, transparency, interlaced), **BMP**: 1 to 32 bits, also run-length encoded. Damaged files raise an `OSError`.
* `open` takes a path, bytes, or anything with `read()` (`io.BytesIO`); `save` a path or anything with `write()`.
* A pixel can be used as a number (`L`) and as a tuple (`RGB`), whatever the mode: `im.getpixel((0, 0)) == 5`, `r, g, b = im.getpixel((0, 0))`, `int(...)`.

The results are Pillow's, compared on 17,000 random operations. Only where `resize` changes both sides, the order of the two steps can be another one,
which may change a number slightly. Not there: JPEG, GIF, TIFF, `ImageDraw`, `ImageFilter`, `quantize`.

Milliseconds for a picture of 1024 x 1024 pixels RGBA, on one core, against Pillow 13:

| | Cypra | Pillow |
|---|---|---|
| open PNG | 8.1 | 10.4 |
| save PNG | 182 | 153 |
| resize to half, bicubic | 13.9 | 13.4 |
| resize to double, bilinear | 30 | 41 |
| rotate by 30 degrees | 2.2 | 1.4 |
| alpha_composite | 6.2 | 3.7 |
