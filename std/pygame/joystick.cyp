# pygame.joystick: game controllers (Xbox and all others that Windows shows as such, up to four), through XInput.
#
#     pygame.init()
#     pads = [pygame.joystick.Joystick(i) for i in range(pygame.joystick.get_count())]
#     for event in pygame.event.get():
#         if event.type == pygame.JOYDEVICEADDED: pads.append(pygame.joystick.Joystick(event.device_index))
#         elif event.type == pygame.JOYBUTTONDOWN and event.button == 0: jump()
#     x, y = pads[0].get_axis(0), pads[0].get_axis(1)
#
# Numbers as in pygame 2 for an Xbox 360 controller. Axes (-1 to 1): 0 and 1 left stick (right, down), 2 left trigger (-1: free), 3 and 4 right stick, 5 right
# trigger. Buttons: 0 A, 1 B, 2 X, 3 Y, 4 and 5 shoulders, 6 back, 7 start, 8 and 9 the sticks, 10 the one in the middle. Hat 0: the cross, (right, up).
#
# The numbers are those of the last pygame.event.get() or pump(). Sticks never rest at exactly 0: with(axis, deadzone) of your own, or dead() below.
# Other than in pygame, event.hat_value holds the position of the cross, as event.value is a fraction; there are no balls. Not on Linux yet.

import pygame._window as _w
import time as _time
from pygame.surface import error
from pygame.constants import JOYAXISMOTION, JOYHATMOTION, JOYBUTTONDOWN, JOYBUTTONUP, JOYDEVICEADDED, JOYDEVICEREMOVED

extern "gamepad.h" def cyj_start() -> bool
extern "gamepad.h" def cyj_stop()
extern "gamepad.h" def cyj_read(i: int, out: list[int]) -> bool
extern "gamepad.h" def cyj_rumble(i: int, low: float, high: float) -> bool
extern "gamepad.h" def cyj_power(i: int) -> int
extern "gamepad.h" def cyj_threads() -> int
extern "gamepad.h" def cyj_pretend(i: int, here: bool, buttons: int, lt: int, rt: int, lx: int, ly: int, rx: int, ry: int)

# The bits of XInput for the buttons 0 ... 10
_BITS = (0x1000, 0x2000, 0x4000, 0x8000, 0x100, 0x200, 0x20, 0x10, 0x40, 0x80, 0x400)
class _Pad:
    place: int
    here: bool = False
    instance: int = -1          # another number each time a controller is plugged in
    opened: bool = False        # a Joystick exists: only then come events
    axes: list[int] = [0, 0, -32768, 0, 0, -32768]
    buttons: int = 0
    hat: (int, int) = (0, 0)
    quiet_at: float = 0.0       # when the rumbling ends
class _State:
    on: bool = False
    registered: bool = False
    count: int = 0
    pads: list[_Pad] = [_Pad(i) for i in range(4)]
    v: list[int] = [0] * 7
_s = _State()

def init():
    if _s.on: return
    _s.on = cyj_start()
    if not _s.registered:
        _s.registered = True
        _w.state.sources.append(_poll)
    _poll()
def quit():
    if not _s.on: return
    for p in _s.pads:
        if p.quiet_at > 0.0: cyj_rumble(p.place, 0.0, 0.0)
    cyj_stop()
    _s.on = False
    _s.pads = [_Pad(i) for i in range(4)]
def get_init() -> bool: return _s.on
def _here() -> list[_Pad]: return [p for p in _s.pads if p.here]
def get_count() -> int:
    if not _s.on: raise error("joystick system not initialized")
    return len(_here())
# A rest position that is not exactly 0 becomes 0, and the way from `zone` to 1 becomes the way from 0 to 1. (Not in pygame)
def dead(value: float, zone: float = 0.15) -> float:
    if abs(value) <= zone: return 0.0
    v = (abs(value) - zone) / (1.0 - zone)
    return min(v, 1.0) if value > 0.0 else -min(v, 1.0)

def _post(p: _Pad, type: int, what: str, number: int = 0, value: float = 0.0, hat: (int, int) = (0, 0)):
    e = _w.Event(type)
    e._joystick(_here().index(p) if p.here else 0, p.instance, what, number, value, hat)
    _w.post(e)
# Called by pygame.event at every pump
def _poll():
    if not _s.on: return
    for p in _s.pads:
        if not cyj_read(p.place, _s.v):
            if p.here:
                p.here = False
                _post(p, JOYDEVICEREMOVED, "removed")
                p.opened = False
            continue
        if not p.here:
            p.here, p.instance = True, _s.count
            _s.count += 1
            _post(p, JOYDEVICEADDED, "added")
        v = _s.v
        axes = [v[3], -max(v[4], -32767), v[1] * 257 - 32768, v[5], -max(v[6], -32767), v[2] * 257 - 32768]
        hat = (v[0] >> 3 & 1) - (v[0] >> 2 & 1), (v[0] & 1) - (v[0] >> 1 & 1)
        old_axes, old, old_hat = p.axes, p.buttons, p.hat
        p.axes, p.buttons, p.hat = axes, v[0], hat
        if p.opened:
            for i in range(6):
                if axes[i] != old_axes[i]: _post(p, JOYAXISMOTION, "axis", i, axes[i] / 32768.0)
            for i, bit in enumerate(_BITS):
                if (v[0] ^ old) & bit: _post(p, JOYBUTTONDOWN if v[0] & bit else JOYBUTTONUP, "button", i)
            if hat != old_hat: _post(p, JOYHATMOTION, "hat", 0, 0.0, hat)
        if p.quiet_at > 0.0 and _time.monotonic() > p.quiet_at:
            p.quiet_at = 0.0
            cyj_rumble(p.place, 0.0, 0.0)

class Joystick:
    _p: _Pad
    _id: int
    _instance: int
    _on: bool
    def __init__(self, id: int):
        if not _s.on: raise error("joystick system not initialized")
        here = _here()
        if id < 0 or id >= len(here): raise error("Invalid joystick device number")
        self._p = here[id]
        self._id = id
        self._instance = self._p.instance
        self._on = True
        self._p.opened = True
    def init(self): self._on = True
    def quit(self): self._on = False
    def get_init(self) -> bool: return self._on
    # After unplugging everything is at rest
    def _pad(self) -> _Pad:
        if not self._on: raise error("Joystick not initialized")
        return self._p if self._p.here and self._p.instance == self._instance else _Pad(self._p.place)
    def get_id(self) -> int: return self._id
    def get_instance_id(self) -> int: return self._instance
    def get_guid(self) -> str: return "030000005e0400008e02000000007801"
    def get_name(self) -> str: return "Xbox 360 Controller"
    # "empty", "low", "medium", "full", "wired" or "unknown"
    def get_power_level(self) -> str:
        k = cyj_power(self._pad().place)
        return "unknown" if k < 0 or k > 4 else ["empty", "low", "medium", "full", "wired"][k]
    def get_numaxes(self) -> int: return 6
    def get_axis(self, axis_number: int) -> float:
        if axis_number < 0 or axis_number > 5: raise error("Invalid joystick axis")
        return self._pad().axes[axis_number] / 32768.0
    def get_numballs(self) -> int: return 0
    def get_numbuttons(self) -> int: return 11
    def get_button(self, button: int) -> bool:
        if button < 0 or button > 10: raise error("Invalid joystick button")
        bit = 0
        for i, b in enumerate(_BITS):
            if i == button: bit = b
        return self._pad().buttons & bit != 0
    def get_numhats(self) -> int: return 1
    def get_hat(self, hat_number: int) -> (int, int):
        if hat_number != 0: raise error("Invalid joystick hat")
        return self._pad().hat
    # Strengths from 0 to 1 of the heavy and the light motor, duration in milliseconds (0: until stop_rumble()). False when it cannot rumble
    def rumble(self, low_frequency: float, high_frequency: float, duration: int) -> bool:
        p = self._pad()
        p.quiet_at = _time.monotonic() + duration / 1000.0 if duration > 0 else 0.0
        return cyj_rumble(p.place, min(max(low_frequency, 0.0), 1.0), min(max(high_frequency, 0.0), 1.0))
    def stop_rumble(self): cyj_rumble(self._pad().place, 0.0, 0.0)
