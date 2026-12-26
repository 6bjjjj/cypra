# pygame.sprite: things with a picture and a place, and groups of them.
#
#     class Rock(pygame.sprite.Sprite):
#         def __init__(self, x):
#             super().__init__()
#             self.image = pygame.Surface((20, 20))
#             self.rect = self.image.get_rect(center=(x, 0))
#         def update(self, dt): self.rect.y += int(100 * dt)
#     rocks = pygame.sprite.Group()
#     rocks.add(Rock(50))
#     rocks.update(clock.dt); rocks.draw(screen)
#     for r in pygame.sprite.spritecollide(player, rocks, True): score += 1
#
# A group holds sprites of one class (and its subclasses), so its methods know what the sprites can do: rocks.sprites()[0] is a Rock. A group for all kinds is
# pygame.sprite.Group[pygame.sprite.Sprite](); update() of such a group calls update(dt: float = 0.0) of each class.

import math
from pygame.rect import Rect
from pygame.surface import Surface
import pygame.mask as _mask

class Sprite:
    image: Surface
    rect: Rect
    layer: int = 0
    _groups: list[AbstractGroup] = []
    def __init__(self):
        self.image = Surface((0, 0))
        self.rect = Rect(0, 0, 0, 0)
    def update(self, dt: float = 0.0): pass
    def add(self, group: AbstractGroup): group._put(self)
    def remove(self, group: AbstractGroup): group._drop(self)
    # Out of all groups
    def kill(self):
        for g in self._groups.copy(): g._drop(self)
    def alive(self) -> bool: return len(self._groups) > 0
    def groups(self) -> list[AbstractGroup]: return self._groups.copy()
class AbstractGroup:
    def _drop(self, s: Sprite): pass
    def _put(self, s: Sprite): raise TypeError("use group.add(sprite)")

class Group[T](AbstractGroup):
    _all: list[T] = []
    _layered: bool = False
    def __init__(self, *sprites: T):
        for s in sprites: self._one(s)
    def add(self, sprite: T, *more: T):
        self._one(sprite)
        for s in more: self._one(s)
    def _one(self, s: T):
        if self.has(s): return
        if self._layered:
            i = len(self._all)
            while i > 0 and self._all[i - 1].layer > s.layer: i -= 1
            self._all.insert(i, s)
        else: self._all.append(s)
        s._groups.append(self)
    def extend(self, sprites: list[T]):
        for s in sprites: self._one(s)
    def remove(self, sprite: T): self._drop(sprite)
    def _drop(self, s: Sprite):
        for i, x in enumerate(self._all):
            if x is s:
                del self._all[i]
                break
        for i, g in enumerate(s._groups):
            if g is self:
                del s._groups[i]
                break
    def has(self, sprite: T) -> bool:
        for g in sprite._groups:
            if g is self: return True
        return False
    def __contains__(self, sprite: T) -> bool: return self.has(sprite)
    def sprites(self) -> list[T]: return self._all.copy()
    def copy(self) -> Group[T]:
        g = Group[T]()
        g.extend(self._all)
        return g
    def __len__(self) -> int: return len(self._all)
    def __bool__(self) -> bool: return len(self._all) > 0
    def __iter__(self) -> Iterator[T]:
        for s in self._all.copy(): yield s
    # Calls update() of every sprite with these arguments
    def update(self, *args):
        for s in self._all.copy(): s.update(*args)
    def draw(self, surface: Surface) -> list[Rect]: return [surface.blit(s.image, s.rect) for s in self._all]
    # Puts the background back where sprites have been drawn
    def clear(self, surface: Surface, bgd: Surface):
        for s in self._all: surface.blit(bgd, s.rect, s.rect)
    def empty(self):
        for s in self._all.copy(): self._drop(s)
# At most one sprite: adding another one takes the first out
class GroupSingle[T](Group[T]):
    def __init__(self, *sprites: T):
        super().__init__()
        for s in sprites: self._one(s)
    def _one(self, s: T):
        self.empty()
        self._all.append(s)
        s._groups.append(self)
    @property
    def sprite(self) -> T:
        if not self._all: raise ValueError("the group is empty")
        return self._all[0]
    @sprite.setter
    def sprite(self, s: T): self._one(s)
# Draws sprites with a smaller number in `layer` first
def LayeredUpdates[T]() -> Group[T]:
    g = Group[T]()
    g._layered = True
    return g

# ---------------------------------------------------------------- collisions; these functions can be given to the ones below

def collide_rect(left, right) -> bool: return left.rect.colliderect(right.rect)
def collide_rect_ratio(ratio: float): return lambda left, right: left.rect.scale_by(ratio).colliderect(right.rect.scale_by(ratio))
def _radius(s) -> float: return s.radius if hasattr(s, "radius") else math.sqrt(s.rect.w ** 2 + s.rect.h ** 2) / 2
# With the field `radius`, or the circle around the rectangle
def collide_circle(left, right) -> bool:
    dx, dy = left.rect.centerx - right.rect.centerx, left.rect.centery - right.rect.centery
    r = _radius(left) + _radius(right)
    return dx * dx + dy * dy <= r * r
def collide_circle_ratio(ratio: float):
    def f(left, right) -> bool:
        dx, dy = left.rect.centerx - right.rect.centerx, left.rect.centery - right.rect.centery
        r = (_radius(left) + _radius(right)) * ratio
        return dx * dx + dy * dy <= r * r
    return f
# Exact to the pixel
def collide_mask(left, right) -> (int, int)?: return _mask.from_surface(left.image).overlap(_mask.from_surface(right.image), (right.rect.x - left.rect.x, right.rect.y - left.rect.y))

# colliderect for a rectangle that is not turned over, with its edges known
@inline
def _meets(x0: int, y0: int, x1: int, y1: int, a: Rect, r: Rect) -> bool:
    if r.w > 0 and r.h > 0: return r.x < x1 and x0 < r.x + r.w and r.y < y1 and y0 < r.y + r.h
    return a.colliderect(r)
def _hit(a, b, collided) -> bool:
    if collided is None: return a.rect.colliderect(b.rect)
    else:
        r = collided(a, b)
        if isinstance(r, bool): return r
        else: return r is not None
# The sprites of the group that touch this one; dokill takes them out of all groups
def spritecollide(sprite, group, dokill: bool = False, collided=None):
    if collided is None:                        # most calls: only the rectangles, and nothing is copied on the way
        a = sprite.rect
        if a.w > 0 and a.h > 0: out = [s for s in group._all if _meets(a.x, a.y, a.x + a.w, a.y + a.h, a, s.rect)]
        else: out = [s for s in group._all if a.colliderect(s.rect)]
    else: out = [s for s in group._all if _hit(sprite, s, collided)]
    if dokill:
        for s in out: s.kill()
    return out
def spritecollideany(sprite, group, collided=None):
    for s in group._all:
        if _hit(sprite, s, collided): return s
    return None
# {sprite of the first group: [those of the second that touch it]}
def groupcollide(groupa, groupb, dokilla: bool, dokillb: bool, collided=None):
    out = {}
    for a in groupa:
        hits = spritecollide(a, groupb, False, collided)
        if hits:
            out[a] = hits
            if dokilla: a.kill()
    if dokillb:
        for hs in out.values():
            for h in hs: h.kill()
    return out
