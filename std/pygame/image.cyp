# pygame.image: pictures from files, into files and as bytes.
#
#     ship = pygame.image.load("ship.png").convert_alpha()
#     pygame.image.save(screen, "shot.png")
#     pygame.image.frombytes(fbo.read(components=4), fbo.size, "RGBA", True)      # OpenGL has the lowest row first, so it is flipped
#
# PNG and BMP, read and written by the module PIL.Image; there is no JPEG.

import PIL.Image as _pil
import _pixels
from pygame.surface import Surface, error

# A surface with alpha when the picture has some. `file`: a path, or the content of a file as bytes
def load(file, namehint: str = "") -> Surface:
    try: im = _pil.open(file)
    except FileNotFoundError as e: raise e
    except (OSError, ValueError) as e: raise error(f"the picture cannot be read: {e}")
    mode = "RGBA" if im.has_transparency_data else "RGB"
    im = im.convert(mode)
    return frombytes(im.tobytes(), im.size, mode)
def load_extended(file, namehint: str = "") -> Surface: return load(file)
def save(surface: Surface, filename: str, namehint: str = ""):
    mode = "RGBA" if surface._alpha else "RGB"
    _pil.frombytes(mode, (surface.width, surface.height), tobytes(surface, mode)).save(filename)
def save_extended(surface: Surface, filename: str, namehint: str = ""): save(surface, filename)
def get_extended() -> bool: return True

def tobytes(surface: Surface, format: str, flipped: bool = False) -> bytes:
    n = 4 if len(format) == 4 else 3
    if format not in ("RGB", "RGBA", "BGR", "BGRA"): raise ValueError(f"format {format!r}: RGB, RGBA, BGR and BGRA are possible")
    out = [u8(0)] * (surface.width * surface.height * n)
    _pixels.to_bytes(out, surface._px, surface._o, surface._p, surface.width, surface.height, n, format[0] == "B", flipped)
    return out
def frombytes(data: bytes, size: (int, int), format: str, flipped: bool = False) -> Surface:
    n = 4 if len(format) == 4 else 3
    if format not in ("RGB", "RGBA", "BGR", "BGRA"): raise ValueError(f"format {format!r}: RGB, RGBA, BGR and BGRA are possible")
    if len(data) != size[0] * size[1] * n: raise ValueError(f"{size[0]} x {size[1]} pixels {format} are {size[0] * size[1] * n} bytes, not {len(data)}")
    s = Surface(size, 0x10000 if n == 4 else 0)
    _pixels.from_bytes(s._px, data, size[0], size[1], n, size[0] * n, format[0] == "B", flipped, n == 3)
    return s
# The older names
def tostring(surface: Surface, format: str, flipped: bool = False) -> bytes: return tobytes(surface, format, flipped)
def fromstring(data: bytes, size: (int, int), format: str, flipped: bool = False) -> Surface: return frombytes(data, size, format, flipped)
def frombuffer(data: bytes, size: (int, int), format: str) -> Surface: return frombytes(data, size, format)
