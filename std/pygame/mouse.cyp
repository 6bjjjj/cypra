# pygame.mouse: place, buttons and pointer of the mouse.
#
#     x, y = pygame.mouse.get_pos()
#     left, middle, right = pygame.mouse.get_pressed()
#     pygame.mouse.set_relative_mode(True)         # for looking around: the pointer vanishes, event.rel and get_rel() give the way
#
# In relative mode the numbers come from the mouse itself, without the acceleration of the system and without a border.

import pygame._window as _w
from pygame._window import state
from pygame.surface import Surface

def get_pos() -> (int, int): return state.pos
def get_rel() -> (int, int):
    r = state.way
    state.way = (0, 0)
    return r
# Three buttons (left, middle, right), or with num_buttons=5 use get_pressed5()
def get_pressed(num_buttons: int = 3) -> (bool, bool, bool): return (state.buttons & 1 != 0, state.buttons & 2 != 0, state.buttons & 4 != 0)
def get_pressed5() -> (bool, bool, bool, bool, bool): return (state.buttons & 1 != 0, state.buttons & 2 != 0, state.buttons & 4 != 0, state.buttons & 8 != 0, state.buttons & 16 != 0)
# Since the last pump
def get_just_pressed() -> (bool, bool, bool): return (state.clicked & 1 != 0, state.clicked & 2 != 0, state.clicked & 4 != 0)
def get_just_released() -> (bool, bool, bool): return (state.unclicked & 1 != 0, state.unclicked & 2 != 0, state.unclicked & 4 != 0)
def set_pos(x, y=None):
    if y is None: a, b = int(x[0]), int(x[1])
    else: a, b = int(x), int(y)
    state.pos = (a, b)
    s = state.screen
    r = _w.area()
    if s is not None and not state.graphics and s.width > 0 and s.height > 0: _w.cyw_do(_w.DO_WARP, r[0] + a * r[2] // s.width, r[1] + b * r[3] // s.height, 0, 0)
    else: _w.cyw_do(_w.DO_WARP, a, b, 0, 0)
def set_visible(value: bool) -> bool:
    old = state.visible
    state.visible = value
    _w.cyw_do(_w.DO_CURSOR, 1 if value else 0, 0, 0, 0)
    _w.update_mouse()
    return old
def get_visible() -> bool: return state.visible
def get_focused() -> bool: return state.inside
def set_relative_mode(enable: bool):
    state.relative = enable
    _w.update_mouse()
def get_relative_mode() -> bool: return state.relative
# One of the shapes SYSTEM_CURSOR_..., or a surface with the point that clicks: set_cursor((4, 4), surface)
def set_cursor(cursor, surface=None):
    if surface is None: _w.cyw_do(_w.DO_CURSOR, 2, int(cursor), 0, 0)
    else:
        s = surface.convert_alpha()
        if not _w.cyw_do_picture(_w.DO_PICTURE_CURSOR, s._px, s.width, s.height, int(cursor[0]), int(cursor[1])): raise _w.error("the picture cannot be a cursor")
