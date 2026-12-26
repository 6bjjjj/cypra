# pygame.key: the keyboard.
#
#     keys = pygame.key.get_pressed()
#     if keys[pygame.K_LEFT] or keys[pygame.K_a]: x -= speed
#
# K_a and the other letters mean the key that has this letter on a Latin keyboard, also while an Arabic layout is active. What the user writes comes
# as TEXTINPUT events and event.unicode.

import pygame._window as _w
from pygame._window import state

_NAMES = {13: "return", 27: "escape", 8: "backspace", 9: "tab", 32: "space", 127: "delete", 1073741881: "caps lock", 1073741882: "f1", 1073741883: "f2", 1073741884: "f3", 1073741885: "f4", 1073741886: "f5", 1073741887: "f6", 1073741888: "f7", 1073741889: "f8", 1073741890: "f9", 1073741891: "f10", 1073741892: "f11", 1073741893: "f12", 1073741928: "f13", 1073741929: "f14", 1073741930: "f15", 1073741894: "print screen", 1073741895: "scroll lock", 1073741896: "break", 1073741897: "insert", 1073741898: "home", 1073741899: "page up", 1073741901: "end", 1073741902: "page down", 1073741903: "right", 1073741904: "left", 1073741905: "down", 1073741906: "up", 1073741907: "numlock", 1073741908: "[/]", 1073741909: "[*]", 1073741910: "[-]", 1073741911: "[+]", 1073741912: "enter", 1073741923: "[.]", 1073741927: "equals", 1073741942: "menu", 1073742048: "left ctrl", 1073742049: "left shift", 1073742050: "left alt", 1073742051: "left meta", 1073742052: "right ctrl", 1073742053: "right shift", 1073742054: "right alt", 1073742055: "right meta", 1073742081: "alt gr", 1073741913: "[1]", 1073741914: "[2]", 1073741915: "[3]", 1073741916: "[4]", 1073741917: "[5]", 1073741918: "[6]", 1073741919: "[7]", 1073741920: "[8]", 1073741921: "[9]", 1073741922: "[0]"}
# Letters, digits and signs: their places on the keyboard
_PLACES = {97: 4, 98: 5, 99: 6, 100: 7, 101: 8, 102: 9, 103: 10, 104: 11, 105: 12, 106: 13, 107: 14, 108: 15, 109: 16, 110: 17, 111: 18, 112: 19, 113: 20, 114: 21, 115: 22, 116: 23, 117: 24, 118: 25, 119: 26, 120: 27, 121: 28, 122: 29, 49: 30, 50: 31, 51: 32, 52: 33, 53: 34, 54: 35, 55: 36, 56: 37, 57: 38, 48: 39, 13: 40, 27: 41, 8: 42, 9: 43, 32: 44, 45: 45, 61: 46, 91: 47, 93: 48, 92: 49, 59: 51, 39: 52, 96: 53, 44: 54, 46: 55, 47: 56, 127: 76}

def _place(key: int) -> int: return key & 511 if key & 1 << 30 else _PLACES.get(key, 0)
# Is a key held? The index is a constant K_...
struct ScancodeWrapper:
    _down: list[bool]
    def __getitem__(self, key: int) -> bool: return self._down[_place(key)]
    def __len__(self) -> int: return 512
def get_pressed() -> ScancodeWrapper: return ScancodeWrapper(state.down)
# Since the last pump (event.get() makes one)
def get_just_pressed() -> ScancodeWrapper: return ScancodeWrapper(state.pressed)
def get_just_released() -> ScancodeWrapper: return ScancodeWrapper(state.released)
def get_focused() -> bool: return state.focus
def get_mods() -> int: return state.mod
def set_mods(mods: int): state.mod = mods
# Held keys send KEYDOWN again: the first time after `delay` ms, then every `interval` ms. Without arguments they do not
def set_repeat(delay: int = 0, interval: int = 0):
    if delay < 0 or interval < 0: raise ValueError("delay value must be >= 0")
    state.delay = delay * 1_000_000
    state.interval = (interval if interval > 0 else delay) * 1_000_000
def get_repeat() -> (int, int): return (state.delay // 1_000_000, state.interval // 1_000_000)
def name(key: int) -> str: return _NAMES.get(key) ?? (chr(key) if 32 < key < 127 else "unknown key")
def key_code(name: str) -> int:
    for k, n in _NAMES.items():
        if n == name.lower(): return k
    if len(name) == 1 and 32 < ord(name) < 127: return ord(name.lower())
    raise ValueError("unknown key name")
def start_text_input(): state.text = True
def stop_text_input(): state.text = False
def set_text_input_rect(rect): pass
