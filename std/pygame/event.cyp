# pygame.event: what the user does, in the order in which it happened.
#
#     for event in pygame.event.get():
#         if event.type == pygame.QUIT: running = False
#         elif event.type == pygame.KEYDOWN and event.key == pygame.K_SPACE: jump()
#
# A thread of its own collects the events, so none is lost or late while the program calculates; event.timestamp tells when it happened (ms).
# Attributes that are not in the list of pygame go into a dict: post(Event(MY, {"points": 5})), then event.dict["points"].

import pygame._window as _w
from pygame._window import Event, state, post, cyw_now, cyw_wait_until
from pygame.constants import *

_custom = [USEREVENT]
def custom_type() -> int:
    _custom[0] += 1
    if _custom[0] >= NUMEVENTS: raise _w.error("pygame.event.custom_type made too many event types.")
    return _custom[0]
def _types(t) -> set[int]:
    if isinstance(t, int): return {t}
    else: return {x for x in t}
def pump(): _w.pump()
# All events that are waiting, or only those of some types (a number or a list); the others stay
def get(eventtype=None, pump: bool = True, exclude=None) -> list[Event]:
    if pump: _w.pump()
    if eventtype is None:
        if exclude is None:
            all = state.queue
            state.queue = []
            return all
        else:
            no = _types(exclude)
            out = [e for e in state.queue if e.type not in no]
            state.queue = [e for e in state.queue if e.type in no]
            return out
    else:
        want = _types(eventtype)
        out = [e for e in state.queue if e.type in want]
        state.queue = [e for e in state.queue if e.type not in want]
        return out
# The next event, or one of the type NOEVENT
def poll() -> Event:
    _w.pump()
    return state.queue.pop(0) if state.queue else Event(NOEVENT)
# Waits for the next event; with a timeout (ms) NOEVENT comes when there was none
def wait(timeout: int = 0) -> Event:
    end = cyw_now() + timeout * 1_000_000
    while True:
        e = poll()
        now = cyw_now()
        if e.type != NOEVENT or (timeout > 0 and now >= end): return e
        cyw_wait_until(min(now + 2_000_000, end) if timeout > 0 else now + 2_000_000, False)
def peek(eventtype=None, pump: bool = True) -> bool:
    if pump: _w.pump()
    if eventtype is None: return len(state.queue) > 0
    else:
        want = _types(eventtype)
        return any(e.type in want for e in state.queue)
def clear(eventtype=None, pump: bool = True): get(eventtype, pump)
def event_name(type: int) -> str: return _w.type_name(type)
# Events of these types do not get into the queue; None: of all types
def set_blocked(type):
    if type is None:
        for t in _w._TYPE_NAMES.keys(): state.blocked.add(t)
    else:
        for t in _types(type): state.blocked.add(t)
def set_allowed(type):
    if type is None: state.blocked.clear()
    else:
        for t in _types(type): state.blocked.discard(t)
def get_blocked(type) -> bool: return any(t in state.blocked for t in _types(type))
# The mouse cannot leave the window. Together with mouse.set_visible(False) it becomes a device without a place, see mouse.set_relative_mode
def set_grab(grab: bool):
    state.grab = grab
    _w.cyw_do(_w.DO_GRAB, 1 if grab else 0, 0, 0, 0)
    _w.update_mouse()
def get_grab() -> bool: return state.grab
# For other devices: f is called at every pump and may post events
def add_source(f: fn() -> None): state.sources.append(f)
