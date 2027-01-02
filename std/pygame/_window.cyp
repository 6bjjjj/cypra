# What the modules display, event, key, mouse and time of pygame share: the window, the queue of events and the state of the devices.
# window.h and its thread collect what happens; _pump() turns it into the events of pygame.

import json
from pygame.constants import *
import _pixels
from pygame.surface import Surface, error

extern "window.h" link "gdi32" def cyw_open(w: int, h: int, x: int, y: int, flags: int, title: str) -> bool
extern "window.h" def cyw_close()
extern "window.h" def cyw_is_open() -> bool
extern "window.h" def cyw_width() -> int
extern "window.h" def cyw_height() -> int
extern "window.h" def cyw_graphics(version: int, debug: bool, compatible: bool, alpha: int, depth: int, stencil: int, samples: int, srgb: bool) -> bool
extern "window.h" def cyw_swap()
extern "window.h" def cyw_interval(n: int) -> bool
extern "window.h" def cyw_put(pixels: ptr, w: int, h: int, x: int, y: int, dw: int, dh: int, wait: bool)
extern "window.h" def cyw_do(what: int, a: int, b: int, c: int, d: int) -> bool
extern "window.h" def cyw_do_text(what: int, s: str) -> bool
extern "window.h" def cyw_do_picture(what: int, pixels: ptr, w: int, h: int, x: int, y: int) -> bool
extern "window.h" def cyw_clipboard() -> str
extern "window.h" def cyw_screen(i: int, what: int) -> int
extern "window.h" def cyw_next(out: ptr) -> bool
extern "window.h" def cyw_event_text() -> str
extern "window.h" def cyw_pretend(kind: int, a: int, b: int, c: int, d: int, e: int, mod: int)
extern "window.h" def cyw_now() -> int threadsafe
extern "window.h" def cyw_wait_until(when: int, spin: bool) threadsafe
extern "glcore.h" def cygl_reason() -> str

DO_TITLE = 1
DO_MODE = 2
DO_MOVE = 3
DO_CURSOR = 4
DO_RELATIVE = 5
DO_GRAB = 6
DO_WARP = 7
DO_RAISE = 8
DO_MINIMIZE = 9
DO_MAXIMIZE = 10
DO_RESTORE = 11
DO_SHOW = 12
DO_ICON = 13
DO_PICTURE_CURSOR = 14
DO_COPY = 15

_TYPE_NAMES = {0: "NoEvent", 256: "Quit", 32768: "ActiveEvent", 768: "KeyDown", 769: "KeyUp", 770: "TextEditing", 771: "TextInput", 1024: "MouseMotion", 1025: "MouseButtonDown",
    1026: "MouseButtonUp", 1027: "MouseWheel", 1536: "JoyAxisMotion", 1537: "JoyBallMotion", 1538: "JoyHatMotion", 1539: "JoyButtonDown", 1540: "JoyButtonUp", 1541: "JoyDeviceAdded",
    1542: "JoyDeviceRemoved", 4096: "DropFile", 32769: "VideoResize", 32770: "VideoExpose", 32774: "WindowShown", 32775: "WindowHidden", 32776: "WindowExposed", 32777: "WindowMoved",
    32778: "WindowResized", 32779: "WindowSizeChanged", 32780: "WindowMinimized", 32781: "WindowMaximized", 32782: "WindowRestored", 32783: "WindowEnter", 32784: "WindowLeave",
    32785: "WindowFocusGained", 32786: "WindowFocusLost", 32787: "WindowClose", 32791: "WindowDisplayChanged"}
def type_name(t: int) -> str: return _TYPE_NAMES.get(t) ?? ("UserEvent" if USEREVENT <= t < NUMEVENTS else "Unknown")

# One event. Which attributes it has depends on its type, as in Python; asking for another one raises AttributeError. Attributes that the program makes up go
# into `dict`: Event(MY_EVENT, {"points": 5}).dict["points"]
class Event:
    type: int
    timestamp: int = 0              # milliseconds since the start, as time.get_ticks()
    _more: dict[str, json.Value] = {}
    def __init__(self, type: int, dict: json.Value? = None, *, key: int? = None, mod: int = 0, unicode: str = "", scancode: int = 0, pos: (int, int)? = None, rel: (int, int)? = None,
            buttons: (int, int, int)? = None, button: int? = None, text: str? = None, x: int? = None, y: int? = None, w: int? = None, h: int? = None, size: (int, int)? = None, code: int? = None,
            gain: int? = None, state: int? = None, axis: int? = None, value: float? = None, hat: int? = None, hat_value: (int, int)? = None, joy: int? = None, instance_id: int? = None, file: str? = None):
        self.type = type
        if dict is not None:
            for k, v in dict.as_obj().items(): self._more[k] = v
        if key is not None: self._key(key, mod, unicode, scancode)
        # (through methods with written types: the attributes would be optional otherwise)
        if button is not None: self._click(button)
        if pos is not None: self._at(pos)
        if rel is not None: self._motion(rel, buttons ?? (0, 0, 0))
        if text is not None: self._text(text)
        if x is not None and y is not None: self._place(x, y)
        if size is not None: self._size(size[0], size[1])
        if w is not None and h is not None: self._size(w, h)
        if code is not None: self._number(code)
        if gain is not None and state is not None: self._active(gain, state)
        if instance_id is not None or joy is not None:
            what = "axis" if axis is not None else "hat" if hat is not None else "button" if button is not None else "none"
            self._joystick(joy ?? 0, instance_id ?? (joy ?? 0), what, axis ?? (hat ?? (button ?? 0)), value ?? 0.0, hat_value ?? (0, 0))
        if file is not None: self._file(file)
    def _key(self, key: int, mod: int, unicode: str, scancode: int):
        self.key = key
        self.mod = mod
        self.unicode = unicode
        self.scancode = scancode
    def _at(self, pos: (int, int)): self.pos = pos
    def _number(self, code: int): self.code = code
    def _mouse(self, pos: (int, int), touch: bool):
        self.pos = pos
        self.touch = touch
    def _motion(self, rel: (int, int), buttons: (int, int, int)):
        self.rel = rel
        self.buttons = buttons
    def _click(self, button: int): self.button = button
    def _wheel(self, x: int, y: int, px: float, py: float):
        self.x = x
        self.y = y
        self.precise_x = px
        self.precise_y = py
        self.flipped = False
        self.which = 0
    def _size(self, w: int, h: int):
        self.w = w
        self.h = h
        self.size = (w, h)
    def _place(self, x: int, y: int):
        self.x = x
        self.y = y
    def _text(self, text: str): self.text = text
    def _file(self, file: str): self.file = file
    def _active(self, gain: int, state: int):
        self.gain = gain
        self.state = state
    # For the module joystick: what = "axis", "button", "hat", "added", "removed"
    def _joystick(self, joy: int, instance_id: int, what: str, number: int, value: float, hat_value: (int, int)):
        self.instance_id = instance_id
        if what == "added": self.device_index = joy
        elif what != "removed": self.joy = joy
        if what == "axis":
            self.axis = number
            self.value = value
        elif what == "button": self.button = number
        elif what == "hat":
            self.hat = number
            self.hat_value = hat_value
    @property
    def dict(self) -> dict[str, json.Value]:
        d = self._more.copy()
        if hasattr(self, "key"): d["key"] = json.of(self.key)
        if hasattr(self, "mod"): d["mod"] = json.of(self.mod)
        if hasattr(self, "unicode"): d["unicode"] = json.of(self.unicode)
        if hasattr(self, "scancode"): d["scancode"] = json.of(self.scancode)
        if hasattr(self, "pos"): d["pos"] = json.of(self.pos)
        if hasattr(self, "rel"): d["rel"] = json.of(self.rel)
        if hasattr(self, "buttons"): d["buttons"] = json.of(self.buttons)
        if hasattr(self, "button"): d["button"] = json.of(self.button)
        if hasattr(self, "text"): d["text"] = json.of(self.text)
        if hasattr(self, "file"): d["file"] = json.of(self.file)
        if hasattr(self, "x"): d["x"] = json.of(self.x)
        if hasattr(self, "y"): d["y"] = json.of(self.y)
        if hasattr(self, "size"): d["size"] = json.of(self.size)
        if hasattr(self, "code"): d["code"] = json.of(self.code)
        if hasattr(self, "gain"): d["gain"] = json.of(self.gain)
        if hasattr(self, "state"): d["state"] = json.of(self.state)
        if hasattr(self, "joy"): d["joy"] = json.of(self.joy)
        if hasattr(self, "axis"): d["axis"] = json.of(self.axis)
        if hasattr(self, "value"): d["value"] = json.of(self.value)
        if hasattr(self, "hat_value"): d["value"] = json.of(self.hat_value)
        return d
    def __repr__(self) -> str: return f"<Event({self.type}-{type_name(self.type)} {self.dict})>"

struct Timer:
    event: Event
    due: int
    every: int                      # ns
    left: int                       # how often still, -1 for ever

class State:
    start: int = cyw_now()
    queue: list[Event] = []
    blocked: set[int] = set()
    timers: list[Timer] = []
    sources: list[fn() -> None] = []        # other devices, asked at every pump
    # the window
    screen: Surface? = None
    flags: int = 0
    caption: str = "pygame window"
    graphics: bool = False
    vsync: int = 0
    focus: bool = False
    inside: bool = False
    minimized: bool = False
    # keyboard; places are those of USB
    down: list[bool] = [False] * 512
    pressed: list[bool] = [False] * 512     # since the last pump
    released: list[bool] = [False] * 512
    mod: int = 0
    delay: int = 0                          # ns until a key repeats, 0: it does not
    interval: int = 0
    last: Event? = None                     # the key that repeats
    due: int = 0
    text: bool = True
    # mouse
    pos: (int, int) = (0, 0)
    way: (int, int) = (0, 0)
    buttons: int = 0                        # bit 0 left, 1 middle, 2 right, 3 and 4 the others
    clicked: int = 0
    unclicked: int = 0
    visible: bool = True
    grab: bool = False
    relative: bool = False                  # asked for by the program
    raw: bool = False                       # what the window does now
    wheel: (int, int) = (0, 0)              # parts of a click that have not been reported
state = State()

def post(e: Event) -> bool:
    if e.type in state.blocked: return False
    if len(state.queue) >= 65535: return False
    state.queue.append(e)
    return True
def _event(type: int, now: int) -> Event:
    e = Event(type)
    e.timestamp = (now - state.start) // 1_000_000
    return e

# How the picture lies in the window: place and size, when it is not simply as big
def area() -> (int, int, int, int):
    s = state.screen
    w, h = cyw_width(), cyw_height()
    if s is None or state.graphics or s.width == 0 or s.height == 0: return (0, 0, w, h)
    if state.flags & (SCALED | FULLSCREEN) == 0 or (s.width == w and s.height == h): return (0, 0, s.width, s.height)
    k = min(w / s.width, h / s.height)
    if k >= 1.0 and state.flags & FULLSCREEN == 0: k = float(int(k))        # whole numbers keep pixels square
    dw, dh = int(s.width * k), int(s.height * k)
    return ((w - dw) // 2, (h - dh) // 2, dw, dh)
def _to_picture(x: int, y: int) -> (int, int):
    s = state.screen
    if s is None or state.graphics or state.flags & (SCALED | FULLSCREEN) == 0: return (x, y)
    a = area()
    if a[2] == 0 or a[3] == 0: return (x, y)
    return (min(max((x - a[0]) * s.width // a[2], 0), s.width - 1), min(max((y - a[1]) * s.height // a[3], 0), s.height - 1))

# The surface of the window gets the size of the window; the object stays the same
def _resize(s: Surface, w: int, h: int):
    px = [u32(0xFF000000)] * (w * h)
    _pixels.blit(px, 0, w, s._px, s._o, s._p, min(w, s.width), min(h, s.height), 0, 0, False, 255, -1)
    s._px = px
    s._p = w
    s.width = w
    s.height = h
    s._clip = (0, 0, w, h)
    s._changes += 1

def _take(e: list[int], text: str):
    kind, a, b, c, d, mod, now = e[0], e[1], e[2], e[3], e[4], e[6], e[7]
    s = state
    if kind == 1:                                       # a key
        s.mod = mod & 0xFFFF
        s.down[b] = a == 1
        again = a == 1 and d == 1
        if not again: (s.pressed if a else s.released)[b] = True
        if again: return                                # pygame repeats by itself, see set_repeat
        k = _event(KEYDOWN if a else KEYUP, now)
        k._key(c, s.mod, chr(e[5]) if e[5] else "", b)
        post(k)
        if a:
            s.last = k
            s.due = now + s.delay
        else:
            l = s.last
            if l is not None and l.scancode == b: s.last = None
    elif kind == 2:
        if s.text:
            k = _event(TEXTINPUT, now)
            k._text(chr(a))
            post(k)
    elif kind == 3 or kind == 4:                        # the mouse moves
        rel = (c, d)
        if kind == 3:
            p = _to_picture(a, b)
            rel = (p[0] - s.pos[0], p[1] - s.pos[1]) if c or d else (0, 0)
            s.pos = p
        s.way = (s.way[0] + rel[0], s.way[1] + rel[1])
        k = _event(MOUSEMOTION, now)
        k._mouse(s.pos, False)
        k._motion(rel, (mod >> 16 & 1, mod >> 17 & 1, mod >> 18 & 1))
        post(k)
    elif kind == 5:
        if not s.raw: s.pos = _to_picture(c, d)
        s.buttons = mod >> 16 & 31
        if a: s.clicked |= 1 << (b - 1)
        else: s.unclicked |= 1 << (b - 1)
        k = _event(MOUSEBUTTONDOWN if a else MOUSEBUTTONUP, now)
        k._mouse(s.pos, False)
        k._click(b if b <= 3 else b + 2)
        post(k)
    elif kind == 6:                                     # the wheel: whole clicks, and what is left over for the next time
        x, y = s.wheel[0] + a, s.wheel[1] + b
        nx, ny = int(x / 120), int(y / 120)
        s.wheel = (x - nx * 120, y - ny * 120)
        k = _event(MOUSEWHEEL, now)
        k._mouse(s.pos, False)
        k._wheel(nx, ny, a / 120, b / 120)
        post(k)
        for i in range(abs(ny)):                        # as in older versions of pygame: buttons 4 and 5
            for t in (MOUSEBUTTONDOWN, MOUSEBUTTONUP):
                k = _event(t, now)
                k._mouse(s.pos, False)
                k._click(4 if ny > 0 else 5)
                post(k)
    elif kind == 7:
        screen = s.screen
        if screen is None: return
        if state.flags & (SCALED | FULLSCREEN) == 0 or s.graphics:
            if screen.width == a and screen.height == b: return
            _resize(screen, a, b)
        for t in (WINDOWRESIZED, WINDOWSIZECHANGED):
            k = _event(t, now)
            k._place(a, b)
            post(k)
        k = _event(VIDEORESIZE, now)
        k._size(screen.width, screen.height)
        post(k)
    elif kind == 8:
        post(_event(WINDOWCLOSE, now))
        post(_event(QUIT, now))
    elif kind == 9:
        s.focus = a == 1
        if not a: s.last = None
        post(_event(WINDOWFOCUSGAINED if a else WINDOWFOCUSLOST, now))
        k = _event(ACTIVEEVENT, now)
        k._active(a, 1)
        post(k)
    elif kind == 10:
        s.inside = a == 1
        post(_event(WINDOWENTER if a else WINDOWLEAVE, now))
        k = _event(ACTIVEEVENT, now)
        k._active(a, 0)
        post(k)
    elif kind == 11:
        s.minimized = a == 1
        post(_event([WINDOWRESTORED, WINDOWMINIMIZED, WINDOWMAXIMIZED, WINDOWSHOWN, WINDOWHIDDEN][a], now))
    elif kind == 12:
        k = _event(WINDOWMOVED, now)
        k._place(a, b)
        post(k)
    elif kind == 13:
        post(_event(WINDOWEXPOSED, now))
        post(_event(VIDEOEXPOSE, now))
    elif kind == 14:
        k = _event(DROPFILE, now)
        k._file(text)
        post(k)
    elif kind == 15: post(_event(WINDOWDISPLAYCHANGED, now))

_room = [0] * 9
# Everything that has happened since the last time goes into the queue
def pump():
    s = state
    for i in range(512):
        s.pressed[i] = False
        s.released[i] = False
    s.clicked = 0
    s.unclicked = 0
    while cyw_next(_room): _take(_room, cyw_event_text() if _room[8] else "")
    now = cyw_now()
    l = s.last
    if l is not None and s.delay > 0:
        n = 0
        while now >= s.due and n < 100:
            k = _event(KEYDOWN, s.due)
            k._key(l.key, s.mod, l.unicode, l.scancode)
            post(k)
            s.due += max(s.interval, 1_000_000)
            n += 1
    if s.timers:
        for i, t in enumerate(s.timers):
            if t.left == 0 or now < t.due: continue
            post(t.event)
            s.timers[i].due = max(t.due + t.every, now - t.every)
            if t.left > 0: s.timers[i].left -= 1
        s.timers = [t for t in s.timers if t.left != 0]
    for f in s.sources: f()
# The mouse as a device without a place: asked for, or as in older programs by hiding and holding it
def update_mouse():
    want = state.relative or (state.grab and not state.visible)
    if want != state.raw:
        state.raw = want
        cyw_do(DO_RELATIVE, 1 if want else 0, 0, 0, 0)
