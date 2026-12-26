from PIL import Image
import random, tempfile, os

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def picture(mode: str, w: int, h: int) -> Image.Image:
    r = random.Random(w * 100 + h)
    n = len(Image.new(mode, (1, 1)).getpixel((0, 0))) if mode != "I;16" else 2
    b = [u8(x * 3 * (k + 1) + y * 5 + r.randrange(9) & 255) for y in range(h) for x in range(w) for k in range(n)]
    if mode == "1": return Image.frombytes("L", (w, h), b).convert("1")
    im = Image.frombytes(mode, (w, h), b)
    if mode == "P":
        im.palette = [u8(i * 7 & 255) for i in range(768)]
    return im
MODES = ("1", "L", "LA", "P", "RGB", "RGBA", "I;16")

test "pixels and colours":
    im = Image.new("RGB", (4, 3), (10, 20, 30))
    im.putpixel((1, 1), "red")
    im.putpixel((-1, 2), "#0080ff")
    r, g, b = im.getpixel((3, 2))
    assert (r, g, b) == (0, 128, 255) and im.getpixel((1, 1)) == (255, 0, 0) and im.getpixel((0, 0))[1] == 20 and im.getpixel((0, 0)) != (10, 20, 31)
    p = im.load()
    p[0, 1] = p[1, 1]
    assert p[0, 1] == (255, 0, 0) and str(p[0, 1]) == "(255, 0, 0)" and im.size == (4, 3) and im.width == 4 and im.mode == "RGB" and len(im.tobytes()) == 36
    g2 = Image.new("L", (2, 2), 7)
    assert g2.getpixel((0, 0)) == 7 and int(g2.getpixel((1, 1))) + 1 == 8 and g2.getpixel((0, 0)) < 8 and Image.new("RGBA", (1, 1)).getpixel((0, 0)) == (0, 0, 0, 0)
    assert Image.new("RGBA", (1, 1), (1, 2, 3)).getpixel((0, 0)) == (1, 2, 3, 255) and Image.new("I;16", (1, 1), 60000).getpixel((0, 0)) == 60000
    assert fails(lambda: im.getpixel((4, 0))) == "IndexError('image index out of range')" and fails(lambda: Image.new("RGB", (2, 2), (1, 2)))[:9] == "TypeError"
    assert fails(lambda: Image.new("XYZ", (1, 1)))[:10] == "ValueError" and fails(lambda: Image.new("L", (-1, 5)))[:10] == "ValueError" and fails(lambda: Image.new("L", (1 << 40, 1 << 40)))[:10] == "ValueError"
    assert fails(lambda: Image.frombytes("RGB", (4, 4), [u8(0)] * 47)) == "ValueError('not enough image data')" and im.getbbox() == (0, 0, 4, 3) and Image.new("L", (3, 3)).getbbox() is None

test "cutting, pasting, turning":
    im = picture("RGB", 20, 10)
    a = im.crop((5, 2, 12, 8))
    assert a.size == (7, 6) and a.getpixel((0, 0)) == im.getpixel((5, 2)) and im.crop((-3, -3, 2, 2)).getpixel((0, 0)) == (0, 0, 0)
    c = im.copy()
    c.paste(a, (0, 0))
    c.paste((1, 2, 3), (18, 8, 30, 30))
    assert c.getpixel((6, 5)) == im.getpixel((11, 7)) and c.getpixel((19, 9)) == (1, 2, 3) and c.getpixel((8, 1)) == im.getpixel((8, 1))
    mask = Image.new("L", (7, 6), 128)
    c.paste((255, 255, 255), (0, 0, 7, 6), mask)
    assert abs(c.getpixel((0, 0))[0] - (im.getpixel((5, 2))[0] + 255) // 2) <= 2
    assert im.transpose(Image.ROTATE_90).size == (10, 20) and im.transpose(Image.ROTATE_90).getpixel((0, 19)) == im.getpixel((0, 0)) and im.rotate(180) == im.transpose(Image.ROTATE_180)
    assert im.transpose(Image.ROTATE_90).transpose(Image.ROTATE_270) == im and im.transpose(Image.TRANSPOSE).transpose(Image.TRANSPOSE) == im and im.rotate(30, expand=True).width > 20
    assert Image.merge("RGB", im.split()) == im and im.getchannel("G").getpixel((3, 3)) == im.getpixel((3, 3))[1]
    clear = Image.new("RGBA", (4, 4), (255, 0, 0, 128))
    under = Image.new("RGBA", (4, 4), (0, 0, 255, 255))
    assert Image.alpha_composite(under, clear).getpixel((0, 0)) == (128, 0, 127, 255) and Image.blend(under, clear, 0.5).getpixel((1, 1)) == (127, 0, 127, 191)
    assert fails(lambda: im.paste(a, (0, 0, 3, 3))) == "ValueError('images do not match')" and fails(lambda: im.crop((5, 5, 2, 9)))[:10] == "ValueError"

test "converting and resizing":
    im = Image.new("RGB", (3, 1), (10, 200, 30))
    assert im.convert("L").getpixel((0, 0)) == 124 and im.convert("RGBA").getpixel((0, 0)) == (10, 200, 30, 255) and im.convert("LA").getpixel((0, 0)) == (124, 255)
    # numbers from Pillow
    d = Image.frombytes("L", (17, 1), [u8(i * 37 & 255) for i in range(17)])
    assert [int(x) for x in d.resize((12, 1), Image.BILINEAR).tobytes()] == [13, 59, 112, 166, 183, 30, 66, 118, 170, 180, 26, 67]
    p = picture("RGBA", 16, 16)
    big = p.resize((64, 64), Image.NEAREST)
    assert big.getpixel((63, 5)) == p.getpixel((15, 1)) and big.convert("RGB").resize((16, 16), Image.BOX) == p.convert("RGB") and p.resize((5, 40)).size == (5, 40) and p.resize((16, 16)) == p
    t = picture("RGB", 40, 20)
    t.thumbnail((10, 10))
    assert t.size == (10, 5) and p.point(lambda v: 255 - v).getpixel((2, 2))[0] == 255 - p.getpixel((2, 2))[0]
    assert Image.new("L", (8, 8), 128).convert("1", 0).tobytes() == [u8(255)] * 8 and sum(Image.new("L", (64, 64), 64).convert("1").histogram()[200:]) in range(900, 1150)
    assert fails(lambda: p.resize((0, 5)))[:10] == "ValueError" and fails(lambda: p.resize((5, 5), 9))[:10] == "ValueError" and fails(lambda: picture("I;16", 4, 4).resize((2, 2), Image.BICUBIC))[:10] == "ValueError"

test "files":
    base = os.path.join(tempfile.gettempdir(), f"cypra_pil_{os.getpid()}")
    for mode in MODES:
        for w, h in [(1, 1), (7, 5), (33, 20)]:
            im = picture(mode, w, h)
            im.save(base + ".png")
            back = Image.open(base + ".png")
            assert back == im and back.format == "PNG" and Image.open(im.encoded("PNG")) == im
            if mode not in ["LA", "I;16"]:
                im.save(base + ".bmp")
                assert Image.open(base + ".bmp").convert("RGB") == im.convert("RGB")
    im = picture("RGB", 5, 5)
    im.info["Title"] = "hill"
    im.save(base + ".png")
    assert Image.open(base + ".png").info["Title"] == "hill"
    os.remove(base + ".png")
    os.remove(base + ".bmp")
    assert "FileNotFoundError" in fails(lambda: Image.open(base + ".png")) and "UnidentifiedImageError" in fails(lambda: Image.open([u8(1), u8(2)])) and fails(lambda: im.save("x.jpg"))[:10] == "ValueError"

test "damaged files":
    r = random.Random(1)
    caught = 0
    for mode in MODES:
        good = [picture(mode, 9, 7).encoded("PNG"), picture(mode if mode not in ["LA", "I;16"] else "L", 9, 7).encoded("BMP")]
        for z in good:
            for i in range(400):
                b = z[:]
                if i % 4 == 0: b = z[:r.randrange(len(z))]
                else:
                    for _ in range(i % 4): b[r.randrange(min(len(b), 70 if i % 2 else 100000))] = u8(r.randrange(256))
                try: assert Image.open(b).width > 0
                except (OSError, ValueError): caught += 1
    assert caught > 1500
