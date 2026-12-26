# `quality`: the same game on every card

A game has settings, players have cards of every speed, and nobody wants to look for the settings that fit. `quality.Governor` measures at the start and while the game runs, and answers two questions: how good may the picture be (`level`), and how large (`scale`)?

```python
import moderngl, quality

q = quality.Governor(ctx, target=60, levels=4, name="mygame", size=(1920, 1080))
settings(q.level)
while running:
    q.begin()
    draw_scene(scale=q.scale)       # into a picture of q.scale times the size of the window
    draw_to_window()
    q.end()
    if q.changed: settings(q.level)
    pygame.display.flip()
```

| | |
|---|---|
| `q.level` | 0, the simplest, to `levels - 1` |
| `q.scale` | width and height of the picture in parts of the window, from `least` (0.5) to `most` (1.0) |
| `q.changed` | `True` in the one frame after which level or scale are new |
| `q.probing` | `True` at the start, while it looks for the level |
| `q.card_ms`, `q.cpu_ms` | what a frame costs: the 85th of 100 times |
| `q.slow` | `"card"` or `"processor"` when the wanted rate is not reached: a smaller picture does not help the processor |
| `q.limits(least, most, level)` | other limits of the scale, for one level or for all |
| `q.add(card_ms, cpu_ms)` | instead of `begin()` and `end()`, for programs with clocks of their own (`Governor(None, ...)`) |
| `q.restart()`, `q.forget()` | search again; forget what was remembered |

What a player has chosen is never replaced: `level=2` is that level, without a search, and `least=0.8, most=0.8` that scale. `first=2` only says where the search begins. A program with clocks of its own names the card (`Governor(None, 60, 4, name="mygame", card=renderer + driver)`), then the level is remembered, too.

The level is searched once, for about a second, and remembered for this card, this driver, `name`, `size` and `target`. After that only the scale moves. With `free=True` the level follows, too, when the scale alone has not been enough for three seconds or not needed for ten.

## How it decides

* The budget is 85 % of the time between two pictures (`share`). The time of the card comes from two marks in the stream of commands, a few frames old, so nothing waits for it.
* **Too slow is certain.** When the 85th of 100 times is over the budget, the scale goes down at once, as far as needed: three quarters of the time are taken to go with the number of points, the rest not.
* **Enough time is a guess.** A card with little to do lowers its clock, so a picture that would need 6 ms can take 12. Therefore 12 of 14 ms do not mean that there is no room. The scale goes up in small steps when there is much room, and now and then it tries one step although there seems to be little. If that fails, it
  goes back within a few frames and waits twice as long before the next try.
* After every change five frames do not count: their times belong to the old settings.
