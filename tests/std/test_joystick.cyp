import time
import pygame.joystick as joystick
import pygame.event as event
from pygame.constants import *

def fails(f) -> str:
    try: f()
    except Exception as e: return repr(e)
    return "no exception"
def kinds() -> list[int]: return [e.type for e in event.get()]

test "controllers come and go":
    assert "not initialized" in fails(lambda: joystick.get_count()) and not joystick.get_init()
    joystick.cyj_pretend(0, False, 0, 0, 0, 0, 0, 0, 0)
    joystick.init()
    assert joystick.get_init() and joystick.get_count() == 0 and "Invalid joystick device number" in fails(lambda: joystick.Joystick(0)) and kinds() == []
    joystick.cyj_pretend(2, True, 0, 0, 0, 0, 0, 0, 0)
    e = event.get()
    assert len(e) == 1 and e[0].type == JOYDEVICEADDED and e[0].device_index == 0 and joystick.get_count() == 1
    # without a Joystick object there are no events from it
    joystick.cyj_pretend(2, True, 0x1000, 0, 0, 0, 0, 0, 0)
    assert kinds() == []
    a = joystick.Joystick(0)
    assert a.get_button(0) and a.get_name() == "Xbox 360 Controller" and (a.get_numaxes(), a.get_numbuttons(), a.get_numhats()) == (6, 11, 1) and a.get_axis(2) == -1.0
    joystick.cyj_pretend(0, True, 0, 0, 0, 0, 0, 0, 0)
    e = event.get()
    assert e[0].type == JOYDEVICEADDED and e[0].instance_id == a.get_instance_id() + 1 and joystick.get_count() == 2
    joystick.cyj_pretend(2, False, 0, 0, 0, 0, 0, 0, 0)
    e = event.get()
    assert e[0].type == JOYDEVICEREMOVED and e[0].instance_id == a.get_instance_id() and not a.get_button(0) and a.get_axis(0) == 0.0

test "sticks, buttons, cross":
    a = joystick.Joystick(0)
    joystick.cyj_pretend(0, True, 0x2000 | 0x400 | 1 | 8, 255, 0, 16384, 32767, -32768, -32768)
    e = event.get()
    assert [x.type for x in e] == [JOYAXISMOTION] * 5 + [JOYBUTTONDOWN] * 2 + [JOYHATMOTION]
    assert e[0].axis == 0 and e[0].value == 0.5 and e[5].button == 1 and e[6].button == 10 and e[7].hat_value == (1, 1) and e[7].joy == 0
    assert a.get_axis(1) == -32767 / 32768 and a.get_axis(2) == 32767 / 32768 and a.get_axis(3) == -1.0 and a.get_axis(4) == 32767 / 32768 and a.get_axis(5) == -1.0
    assert a.get_hat(0) == (1, 1) and [i for i in range(11) if a.get_button(i)] == [1, 10]
    joystick.cyj_pretend(0, True, 2 | 4, 0, 0, 0, 0, 0, 0)
    e = event.get()
    assert [x.type for x in e if x.type != JOYAXISMOTION] == [JOYBUTTONUP, JOYBUTTONUP, JOYHATMOTION] and a.get_hat(0) == (-1, -1)
    assert "Invalid joystick button" in fails(lambda: a.get_button(11)) and "Invalid joystick axis" in fails(lambda: a.get_axis(-1)) and not a.rumble(0.5, 0.5, 100) and a.get_power_level() == "unknown"
    assert joystick.dead(0.1) == 0 and joystick.dead(-1.0) == -1.0 and abs(joystick.dead(0.575) - 0.5) < 1e-9
    a.quit()
    assert "Joystick not initialized" in fails(lambda: a.get_axis(0))
    joystick.quit()
    assert not joystick.get_init()

# Starting again at once takes the thread that has not ended yet. Each one used to stay for ever beside the next: 1 MB and one more waiting thread.
test "starting and stopping many times":
    for _ in range(300):
        joystick.init()
        assert joystick.get_init()
        joystick.quit()
        assert not joystick.get_init()
    time.sleep(0.05)
    assert joystick.cyj_threads() <= 2, joystick.cyj_threads()
