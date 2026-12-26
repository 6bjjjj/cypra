# gl2d: text, boxes and pictures over a scene

Scores, menus and inventories for a program that draws with `moderngl`. Everything between `begin` and `end` is collected and drawn in few calls.

```python
import moderngl, gl2d
ctx = moderngl.create_context(standalone=True)
fbo = ctx.simple_framebuffer((640, 360))
fbo.use()
ui = gl2d.Canvas(ctx, font="segoeui")
ui.begin(fbo.size)
ui.rect((20, 20, 300, 80), (0, 0, 0, 160), radius=12)
ui.rect((20, 20, 300, 80), "white", radius=12, border=2)
ui.text("Hello, Cypra", (300, 40), 28, "gold", align="right", shadow="black")
ui.text("PIXELS", (40, 45), 16, "white", font="pixel")
ui.end()
print(fbo.read((21, 360 - 60, 1, 1), 1)[0] > 200)
```
```text
True
```

`rect(rect, color, radius=, border=)`, `image(texture, rect, area=, color=, radius=)`, `text(text, pos, size, color, align=, font=, shadow=) -> (width, height)`, `text_size(text, size, font)`.
Places are pixels from the left upper corner. A font is one of `pygame.font.get_fonts()`, with `" bold"` behind it if wanted, or `"pixel"`. `end()` puts the flags and the blending of the context back.
