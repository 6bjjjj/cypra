# Sound: pygame.mixer, synth, wave; controllers: pygame.joystick

## Playing: pygame.mixer

```python
import pygame, synth
from pygame import mixer

pygame.init()                                              # the loudspeakers are opened when the first sound is made
thud = mixer.Sound(array=synth.normalize(synth.fade(synth.sine(150, 0.3, to=60), half=0.05)))
thud.set_volume(0.8)
c = thud.play(volume=0.5, pitch=1.1)                       # the first free channel, or None
if c is not None: c.set_volume(1.0, 0.3)                   # left, right
thud.play(at=(3, 0, -5), reach=16)                         # 3 to the right, 5 in front of the listener; silent from 16 on
print(mixer.get_init(), round(thud.get_length(), 2), mixer.get_num_channels())
pygame.quit()
```

* The names are pygame's: `init pre_init quit get_init stop pause unpause fadeout get_busy set_num_channels get_num_channels set_reserved find_channel`,
  `Sound` (`play stop fadeout set_volume get_volume get_num_channels get_length get_raw`), `Channel` (`play stop pause unpause fadeout set_volume get_volume get_busy
  get_sound queue get_queue set_endevent get_endevent set_source_location`), `music` (`load unload play rewind stop pause unpause fadeout set_volume get_volume get_busy set_pos
  get_pos queue set_endevent`).
* New here: `play(volume=, pitch=, at=, reach=)`, `Channel.set_pitch(p)`, `Channel.set_place((right, up, back), reach)`, `mixer.render(seconds)`, `mixer.underruns()`.
* A `Sound` is made from a WAV file (8 to 32 bits, floats, any rate), from bytes in the format of `init()`, or from a list of numbers between -1 and 1.
* There are 8 channels at first; `set_num_channels(32)` or more (up to 256) is right for a game. A queued sound and repetitions follow without a gap.
* Changes of volume, stops and pauses take 3 ms, so nothing clicks. What is louder than 75 % is bent, not cut off.
* A moving listener: call `set_place` once per frame for the channels that matter. `right` is the part of the distance along the right side of the camera, `back` the one
  against its view: with glm `rel = vec3(view * vec4(place, 1))` gives exactly these three numbers.

**Without loudspeakers.** `mixer.init(devicename="memory")` uses no device and no thread: `mixer.render(0.5)` gives the next half second as bytes (16 bits, stereo), the same
for every run. `"off"` plays into nothing in real time, `"mute"` uses the device but sends silence. The variable `CYPRA_AUDIO=off` does it for a program that is not
prepared, for example in tests. Linux has only `"memory"` and `"off"` until now.

**Measured**: 32 voices need 0.26 % of one core, with changed pitch 2.8 %. With 40 voices, all 24 threads calculating and the collector at work, the device
did not run empty once in 6 seconds. The device holds 23 ms of sound (1024 frames), so `play()` is heard about that much later.

## Making sounds: synth

A sound is a `list[f32]`, 44100 numbers per second. Every function gives a new list.

```python
import synth

x = synth.lowpass(synth.noise(0.4, seed=1), 3000, to=300)
x = synth.fade(x, attack=0.005, half=0.06)
x = synth.mix(x, synth.sine(150, 0.3, to=60))
print(len(x), len(synth.to_wav(synth.normalize(x))))       # synth.save("thud.wav", x) writes a file
```
```text
17640 35324
```

* **Sources**: `tone(shape, freq, seconds, to=, vibrato=)` with the shapes sine, triangle, square, saw; `sine`, `noise(seconds, seed, color)` with white, pink, brown; `silence`.
* **Loudness**: `fade(x, attack, half)`, `envelope(x, attack, decay, sustain, release)`, `tremolo`, `gain`, `normalize`, `distort`.
* **Filters**: `lowpass highpass bandpass(x, freq, q, to=)`.
* **Together**: `mix(a, b, ...)`, `add(x, y, seconds)`, `join`, `loop` (no seam), `speed`, `echo`, `reverb`.

`examples/voxel_sounds.cyp` has ten sounds for a world of blocks: `step_grass step_stone step_sand break_block place_block water wind click jump animal`, each with
variants `f(k)`; `break_block` and `place_block` also for wood and earth, `break_block` for glass. `water` (4 s) and `wind` (8 s) repeat without a seam: `play(-1)`.

## WAV files: wave

`wave.open(path, "rb")` and `"wb"` as in Python: `getparams getnchannels getsampwidth getframerate getnframes readframes setpos rewind tell`, `setnchannels setsampwidth
setframerate setparams writeframes close`. The files are the same bytes as Python's.

## Controllers: pygame.joystick

```python
import pygame

pygame.init()
pads = [pygame.joystick.Joystick(i) for i in range(pygame.joystick.get_count())]
for p in pads: print(p.get_name(), p.get_axis(0), p.get_button(0), p.get_hat(0))
for event in pygame.event.get():
    if event.type == pygame.JOYDEVICEADDED: print("new controller", event.device_index)
    elif event.type == pygame.JOYBUTTONDOWN: print("button", event.button)
```

Up to four controllers through XInput, with the numbers of pygame 2 for an Xbox 360 controller: axes 0 and 1 left stick, 2 left trigger, 3 and 4 right stick, 5 right
trigger; buttons 0 A, 1 B, 2 X, 3 Y, 4 and 5 shoulders, 6 back, 7 start, 8 and 9 sticks, 10 middle; hat 0 the cross (its events have `event.hat_value`).
`rumble(low, high, milliseconds)`; `pygame.joystick.dead(value, zone)` takes away the unrest around the middle of a stick.
