# Pictures, with the names of Python's Pillow: opening, saving (PNG and BMP), resizing, cutting, pasting, converting.
#
#   from PIL import Image
#   im = Image.new("RGBA", (64, 64), (0, 0, 0, 0))              # or a colour as text: "red", "#ff8000"
#   im.putpixel((3, 4), (255, 0, 0, 255));  r, g, b, a = im.getpixel((3, 4))
#   im.resize((256, 256), Image.NEAREST).save("big.png")
#   photo = Image.open("big.png").convert("RGB");  photo.crop((0, 0, 100, 50)).tobytes()
#
# Modes: "1" (black and white), "L" (gray), "LA", "P" (palette), "RGB", "RGBA", and "I;16" (gray with 16 bits, for height maps). Damaged files raise an OSError.
# resize, rotate, convert, paste, alpha_composite give Pillow's numbers, to the last bit.
#
# Differences from Pillow: a pixel can be taken for a number and for a tuple, whatever the mode; open() also takes the contents of a file as bytes, and
# im.encoded("PNG") gives them (there is no BytesIO); im.palette is a list of bytes; getextrema() is a list; no JPEG, GIF or TIFF, no drawing (pygame.draw), no filters.
from _pil import Image, Pixel, open_image as open, new, frombytes, frombuffer, fromarray, merge, blend, composite, alpha_composite, UnidentifiedImageError
from _pil import NEAREST, LANCZOS, BILINEAR, BICUBIC, BOX, HAMMING, MAX_IMAGE_PIXELS
from _pil import FLIP_LEFT_RIGHT, FLIP_TOP_BOTTOM, ROTATE_90, ROTATE_180, ROTATE_270, TRANSPOSE, TRANSVERSE
AFFINE = 0
