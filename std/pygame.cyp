# pygame: windows, input and 2D drawing with the names of Python's pygame (2.x, with much of pygame-ce). Written in Cypra.
#
#     import pygame
#     pygame.init()
#     screen = pygame.display.set_mode((640, 480))
#     clock = pygame.time.Clock()
#     x, running = 0.0, True
#     while running:
#         for event in pygame.event.get():
#             if event.type == pygame.QUIT: running = False
#         keys = pygame.key.get_pressed()
#         if keys[pygame.K_RIGHT]: x += 200 * clock.dt
#         screen.fill("midnightblue")
#         pygame.draw.circle(screen, "gold", (x, 240), 30)
#         pygame.display.flip()
#         clock.tick(60)
#     pygame.quit()
#
# The modules: display event key mouse time (window and input), Surface Rect Color draw transform image font mask (2D pictures), math (Vector2,
# Vector3), sprite, mixer (sounds and music), joystick (game controllers). With set_mode(..., pygame.OPENGL) the module moderngl draws into the window.
#
# Differences from Python are listed in docs (pygame). The important ones: Color and the vectors are values, not objects; attributes of your own events are in
# event.dict; surfaces always have 32 bits per pixel; sizes are real pixels of the screen; Clock.tick keeps the rate exactly.

from pygame.constants import *
from pygame.rect import Rect
from pygame.color import Color
from pygame.surface import Surface, error
import pygame.color as color
import pygame.surface as surface
import pygame.display as display
import pygame.event as event
import pygame.key as key
import pygame.mouse as mouse
import pygame.time as time
import pygame.draw as draw
import pygame.transform as transform
import pygame.image as image
import pygame.font as font
import pygame.math as math
import pygame.sprite as sprite
import pygame.mask as mask
import pygame.mixer as mixer
import pygame.joystick as joystick
from pygame.math import Vector2, Vector3
from pygame.mask import Mask

struct _Version:
    ver: str = "2.6.0"
    SDL: (int, int, int) = (2, 30, 0)
version = _Version()

# How many modules work and how many do not. The loudspeakers are opened when the first sound is made
def init() -> (int, int):
    font.init()
    mixer.prepare()
    joystick.init()
    return (9, 0)
_at_end: list[fn() -> None] = []
# Closes the window
def quit():
    for f in _at_end: f()
    _at_end.clear()
    mixer.quit()
    joystick.quit()
    font.quit()
    display.quit()
def get_init() -> bool: return font.get_init()
def register_quit(f: fn() -> None): _at_end.append(f)
def get_error() -> str: return ""
def get_sdl_version() -> (int, int, int): return version.SDL
