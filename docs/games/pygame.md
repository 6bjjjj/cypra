# pygame: windows, input and pictures

Programs written for Python's pygame run with small changes. `moderngl` draws into the same window when it is opened with `pygame.OPENGL`.

```python
import pygame

pygame.init()
screen = pygame.display.set_mode((320, 200), pygame.HIDDEN)      # without HIDDEN the window is shown
clock = pygame.time.Clock()
ball = pygame.Rect(0, 90, 20, 20)
for frame in range(3):                                           # a game writes: while running
    for event in pygame.event.get():
        if event.type == pygame.QUIT: exit()
        if event.type == pygame.KEYDOWN and event.key == pygame.K_SPACE: ball.x = 0
    if pygame.key.get_pressed()[pygame.K_LEFT]: ball.x -= 5
    ball.x += 10
    screen.fill("midnightblue")
    pygame.draw.circle(screen, "gold", ball.center, 10)
    screen.blit(pygame.font.Font(None, 24).render("Score: 5", True, "white"), (200, 10))
    pygame.display.flip()
    clock.tick(60)
print(ball, screen.get_at((40, 100)) == "gold")
pygame.quit()
```
```text
<rect(30, 90, 20, 20)> True
```

## The modules

* **display**: `set_mode(size, flags, vsync=)`, `flip`, `set_caption`, `set_icon`, `toggle_fullscreen`, `Info`, `get_desktop_sizes`, `get_display_scale`, `gl_set_attribute`. Flags: `OPENGL`,
  `RESIZABLE`, `NOFRAME`, `FULLSCREEN` (a window without a border; the resolution of the screen is never changed), `SCALED` (few pixels, shown bigger), `HIDDEN`.
* **event**, **key**, **mouse**: a thread of its own collects what happens, so nothing is lost while the program is busy, and dragging the window does not stop it. `K_w` is the key
  with the W of a Latin keyboard also while an Arabic layout is active; what the user writes arrives as `TEXTINPUT` with `event.text`. `mouse.set_relative_mode(True)` (or
  the older `set_visible(False)` with `event.set_grab(True)`) gives the raw way of the mouse for looking around.
* **time**: `Clock.tick(fps)` keeps the rate to a few microseconds; `clock.dt` is the time of the last frame in seconds, as a float.
* **Surface**, **Rect**, **Color**, **draw**, **transform**, **image**, **mask**, **sprite**, **math** (`Vector2`, `Vector3`): as in Python, with much of pygame-ce (`fblits`, `aacircle`,
  `gaussian_blur`, `box_blur`, `scale_by`, `premul_alpha` ...).
* **font**: `Font(None, 32)`, `Font("file.ttf", 32)`, `SysFont("georgia", 32)`. Arabic letters are joined, right-to-left and left-to-right mix as they should, letters that a font lacks come
  from another one. `Font("pixel", 16)` is Cypra's own font, always there. `render(text, antialias, color, background, wraplength)`.

## Differences from Python

* `Color`, `Vector2` and `Vector3` are values: `a = b` copies. `Rect` and `Surface` are objects, as in Python.
* Every surface has 32 bits per pixel; palettes and 16-bit formats do not exist.
* Attributes of your own events: `Event(MY_EVENT, {"points": 5}).dict["points"]`. Those of pygame can be given by name: `Event(KEYDOWN, key=K_a)`. A hat of a controller gives `event.hat_value`.
* A `Group` holds sprites of one class and its subclasses; for a mix write `pygame.sprite.Group[pygame.sprite.Sprite]()`. `spritecollide(..., collided)` takes functions as in Python.
* Sizes are real pixels: 800 x 600 is small on a screen with 200 %; multiply by `display.get_display_scale()` or use `SCALED`.
* `rect.clipline(...)` gives `None` when the line misses. `mouse.get_pressed5()` tells the five buttons.
* There are no movies, no `freetype`, `surfarray`, `camera`, `midi` and no `FRect`.

For tests, `pygame.HIDDEN` or the variable `CYPRA_WINDOW=hidden` keeps the window invisible; events can be made with `pygame.event.post`.
