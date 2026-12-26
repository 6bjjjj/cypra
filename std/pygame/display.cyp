# pygame.display: the window.
#
#     screen = pygame.display.set_mode((800, 600))                        # draw on this surface, then pygame.display.flip()
#     pygame.display.set_mode((1280, 720), pygame.OPENGL | pygame.DOUBLEBUF | pygame.RESIZABLE, vsync=1)       # then moderngl.create_context()
#     pygame.display.set_mode((0, 0), pygame.FULLSCREEN)                  # the whole screen, without a border
#     pygame.display.set_mode((320, 180), pygame.SCALED | pygame.RESIZABLE)       # few pixels, shown bigger
#     pygame.display.set_mode((640, 480), pygame.HIDDEN)                  # never shown: for tests, with surfaces and with OpenGL
#
# Sizes are real pixels, also on screens where Windows enlarges other programs; get_display_scale() tells by how much. The resolution of the screen is never
# changed: a full screen of another size shows the picture enlarged. When the user changes the size of the window, `screen` changes with it.
# The variable CYPRA_WINDOW of the environment set to "hidden" keeps every window invisible.

import os
import pygame._window as _w
from pygame._window import state, cyw_do, cyw_screen
from pygame.constants import *
from pygame.surface import Surface, error
from pygame.rect import Rect

_attributes: dict[int, int] = {GL_DEPTH_SIZE: 24, GL_STENCIL_SIZE: 8, GL_DOUBLEBUFFER: 1, GL_CONTEXT_PROFILE_MASK: 1}
_made = [0, 0]                      # the size that was asked for

def init(): pass
def get_init() -> bool: return _w.cyw_is_open()
def quit():
    _w.cyw_close()
    state.screen = None
    state.graphics = False
    state.raw = False
    state.focus = False

def _native(flags: int) -> int:     # as window.h numbers them
    f = 1 if flags & RESIZABLE else 0
    if flags & NOFRAME: f |= 2
    if flags & FULLSCREEN: f |= 4
    if flags & HIDDEN or os.environ.get("SDL_VIDEODRIVER", "") == "dummy": f |= 8
    return f
def _look(i: int) -> int: return _attributes.get(i, 0)
# vsync 1: flip() waits for the screen; 0: it does not; -1: only when the program is fast enough
def set_mode(size=(0, 0), flags: int = 0, depth: int = 0, display: int = 0, vsync: int = 0) -> Surface:
    w, h = int(size[0]), int(size[1])
    if w < 0 or h < 0: raise error("Cannot set negative sized display mode")
    n = max(display, 0)
    sw, sh = cyw_screen(n, 2), cyw_screen(n, 3)
    if sw <= 0: raise error(f"there is no display {display}")
    if w == 0: w = sw
    if h == 0: h = sh
    graphics = flags & OPENGL != 0
    ow, oh = w, h
    if flags & SCALED and not flags & FULLSCREEN:       # as big as whole pixels allow
        k = max(min((cyw_screen(n, 6) - 40) // w, (cyw_screen(n, 7) - 60) // h), 1)
        ow, oh = w * k, h * k
    if _w.cyw_is_open() and state.graphics == graphics:
        cyw_do(_w.DO_MODE, ow, oh, _native(flags), 0)
    else:
        x, y = -1, -1
        if n > 0: x, y = cyw_screen(n, 0) + (sw - ow) // 2, cyw_screen(n, 1) + (sh - oh) // 2
        if not _w.cyw_open(ow, oh, x, y, _native(flags), state.caption): raise error(_w.cygl_reason())
        state.raw = False
        if graphics:
            version = _look(GL_CONTEXT_MAJOR_VERSION) * 100 + _look(GL_CONTEXT_MINOR_VERSION) * 10
            if not _w.cyw_graphics(version, _look(GL_CONTEXT_FLAGS) & 1 != 0, _look(GL_CONTEXT_PROFILE_MASK) == 2, _look(GL_ALPHA_SIZE), _look(GL_DEPTH_SIZE), _look(GL_STENCIL_SIZE),
                    _look(GL_MULTISAMPLESAMPLES), _look(GL_FRAMEBUFFER_SRGB_CAPABLE) != 0):
                why = _w.cygl_reason()
                _w.cyw_close()
                raise error(why)
        if not state.visible: cyw_do(_w.DO_CURSOR, 0, 0, 0, 0)
        if state.grab: cyw_do(_w.DO_GRAB, 1, 0, 0, 0)
    state.flags = flags
    state.graphics = graphics
    state.vsync = vsync
    if graphics:
        _w.cyw_interval(vsync)
        w, h = _w.cyw_width(), _w.cyw_height()
        if flags & FULLSCREEN: w, h = sw, sh
    old = state.screen
    _made[0], _made[1] = w, h
    if old is not None:             # the surface that the program has goes on being the window
        if old.width != w or old.height != h: _w._resize(old, w, h)
        old.fill((0, 0, 0))
        _w.update_mouse()
        return old
    s = Surface((w, h))
    state.screen = s
    _w.update_mouse()
    return s
def get_surface() -> Surface?: return state.screen
# Shows what has been drawn
def flip():
    s = state.screen
    if s is None: raise error("Display mode not set")
    if state.graphics: _w.cyw_swap()
    else:
        a = _w.area()
        _w.cyw_put(s._px, s.width, s.height, a[0], a[1], a[2], a[3], state.vsync != 0)
def update(rectangle=None, *more): flip()

def set_caption(title: str, icontitle: str = ""):
    state.caption = title
    _w.cyw_do_text(_w.DO_TITLE, title)
def get_caption() -> (str, str): return (state.caption, state.caption)
def set_icon(surface: Surface):
    s = surface.convert_alpha()
    _w.cyw_do_picture(_w.DO_ICON, s._px, s.width, s.height, 0, 0)
def get_window_size() -> (int, int): return (_w.cyw_width(), _w.cyw_height())
def get_active() -> bool: return _w.cyw_is_open() and not state.minimized and state.flags & HIDDEN == 0
def iconify() -> bool: return cyw_do(_w.DO_MINIMIZE, 0, 0, 0, 0)
def maximize() -> bool: return cyw_do(_w.DO_MAXIMIZE, 0, 0, 0, 0)
def restore() -> bool: return cyw_do(_w.DO_RESTORE, 0, 0, 0, 0)
def set_window_position(position: (int, int)): cyw_do(_w.DO_MOVE, position[0], position[1], 0, 0)
def is_fullscreen() -> bool: return state.flags & FULLSCREEN != 0
# Between the window and the full screen. The size comes with the next events
def toggle_fullscreen() -> bool:
    if not _w.cyw_is_open(): return False
    state.flags ^= FULLSCREEN
    return cyw_do(_w.DO_MODE, _made[0], _made[1], _native(state.flags), 0)

class VideoInfo:
    current_w: int
    current_h: int
    bitsize: int = 32
    bytesize: int = 4
    hw: bool = False
    wm: bool = True
# The size of the window, or of the screen when there is none yet
def Info() -> VideoInfo:
    if _w.cyw_is_open(): return VideoInfo(_w.cyw_width(), _w.cyw_height())
    return VideoInfo(cyw_screen(0, 2), cyw_screen(0, 3))
def get_num_displays() -> int:
    n = 0
    while cyw_screen(n, 2) > 0: n += 1
    return n
def get_desktop_sizes() -> list[(int, int)]: return [(cyw_screen(i, 2), cyw_screen(i, 3)) for i in range(get_num_displays())]
def list_modes(depth: int = 0, flags: int = 0, display: int = 0) -> list[(int, int)]:
    w, h = cyw_screen(display, 2), cyw_screen(display, 3)
    return [(w, h)] + [m for m in [(2560, 1440), (1920, 1080), (1600, 900), (1280, 720), (960, 540), (640, 360)] if m[0] < w and m[1] < h]
def mode_ok(size: (int, int), flags: int = 0, depth: int = 0, display: int = 0) -> int: return 32 if size[0] <= cyw_screen(display, 2) and size[1] <= cyw_screen(display, 3) else 0
def get_desktop_refresh_rates() -> list[int]: return [cyw_screen(i, 4) for i in range(get_num_displays())]
# How much bigger than 1 pixel per point texts and buttons should be: 2.0 on a screen with 200 %
def get_display_scale(display: int = 0) -> float: return cyw_screen(display, 5) / 100
def get_driver() -> str: return "windows" if os.name == "nt" else "none"
def gl_set_attribute(flag: int, value: int): _attributes[flag] = value
def gl_get_attribute(flag: int) -> int: return _look(flag)
def set_vsync(vsync: int):
    state.vsync = vsync
    if state.graphics: _w.cyw_interval(vsync)
# The text of the clipboard
def get_clipboard() -> str: return _w.cyw_clipboard()
def set_clipboard(text: str) -> bool: return _w.cyw_do_text(_w.DO_COPY, text)
