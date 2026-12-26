# pygame.Rect: a rectangle with sides parallel to the axes, made of whole numbers.
#
#     r = Rect(10, 20, 100, 50)            # also Rect((10, 20), (100, 50)), Rect((10, 20, 100, 50)), Rect(other)
#     r.center = (200, 100)                # every corner, side and middle can be read and set
#     if r.colliderect(other): r.right = other.left
#
# It is an object: `a = b` gives a second name to the same rectangle, b.copy() a new one. Where pygame wants a rectangle, a tuple will do. The right and the
# bottom side do not belong to it: two rectangles that touch do not collide.

# Anything that stands for a rectangle: a Rect, four numbers, two pairs, an object with a field `rect`
def rect_of(r) -> Rect:
    if isinstance(r, Rect): return r
    elif isinstance(r, (tuple, list)): return Rect(r)
    else: return r.rect

class Rect:
    x: int
    y: int
    w: int
    h: int
    def __init__(self, left, top=None, width=None, height=None):
        if height is not None:
            self.x = int(left)
            self.y = int(top)
            self.w = int(width)
            self.h = int(height)
        elif top is not None:
            self.x = int(left[0])
            self.y = int(left[1])
            self.w = int(top[0])
            self.h = int(top[1])
        elif isinstance(left, Rect):
            self.x = left.x
            self.y = left.y
            self.w = left.w
            self.h = left.h
        else:
            first = left[0]
            if isinstance(first, (int, float, f32, i32)):
                if len(left) != 4: raise TypeError(f"a rectangle has four numbers, not {len(left)}")
                self.x = int(first)
                self.y = int(left[1])
                self.w = int(left[2])
                self.h = int(left[3])
            else:
                self.x = int(first[0])
                self.y = int(first[1])
                self.w = int(left[1][0])
                self.h = int(left[1][1])

    def __repr__(self) -> str: return f"<rect({self.x}, {self.y}, {self.w}, {self.h})>"
    def __eq__(self, o) -> bool:
        if isinstance(o, Rect): return self.x == o.x and self.y == o.y and self.w == o.w and self.h == o.h
        else: return (self.x, self.y, self.w, self.h) == o
    def __hash__(self) -> int: return hash((self.x, self.y, self.w, self.h))
    def __bool__(self) -> bool: return self.w != 0 and self.h != 0
    def __len__(self) -> int: return 4
    def __iter__(self) -> Iterator[int]:
        yield self.x
        yield self.y
        yield self.w
        yield self.h
    def __getitem__(self, i: int) -> int: return [self.x, self.y, self.w, self.h][i]
    def __setitem__(self, i: int, v: int):
        k = i + 4 if i < 0 else i
        if k == 0: self.x = v
        elif k == 1: self.y = v
        elif k == 2: self.w = v
        elif k == 3: self.h = v
        else: raise IndexError("Invalid rect Index")
    def __contains__(self, r) -> bool:
        if isinstance(r, int): return r == self.x or r == self.y or r == self.w or r == self.h
        else: return self.contains(r)

    # sides and middles
    @property
    def left(self) -> int: return self.x
    @left.setter
    def left(self, v): self.x = int(v)
    @property
    def top(self) -> int: return self.y
    @top.setter
    def top(self, v): self.y = int(v)
    @property
    def width(self) -> int: return self.w
    @width.setter
    def width(self, v): self.w = int(v)
    @property
    def height(self) -> int: return self.h
    @height.setter
    def height(self, v): self.h = int(v)
    @property
    def right(self) -> int: return self.x + self.w
    @right.setter
    def right(self, v): self.x = int(v) - self.w
    @property
    def bottom(self) -> int: return self.y + self.h
    @bottom.setter
    def bottom(self, v): self.y = int(v) - self.h
    @property
    def centerx(self) -> int: return self.x + self.w // 2
    @centerx.setter
    def centerx(self, v): self.x = int(v) - self.w // 2
    @property
    def centery(self) -> int: return self.y + self.h // 2
    @centery.setter
    def centery(self, v): self.y = int(v) - self.h // 2
    # corners and middles as pairs
    @property
    def topleft(self) -> (int, int): return (self.x, self.y)
    @topleft.setter
    def topleft(self, v):
        self.x = int(v[0])
        self.y = int(v[1])
    @property
    def topright(self) -> (int, int): return (self.x + self.w, self.y)
    @topright.setter
    def topright(self, v):
        self.x = int(v[0]) - self.w
        self.y = int(v[1])
    @property
    def bottomleft(self) -> (int, int): return (self.x, self.y + self.h)
    @bottomleft.setter
    def bottomleft(self, v):
        self.x = int(v[0])
        self.y = int(v[1]) - self.h
    @property
    def bottomright(self) -> (int, int): return (self.x + self.w, self.y + self.h)
    @bottomright.setter
    def bottomright(self, v):
        self.x = int(v[0]) - self.w
        self.y = int(v[1]) - self.h
    @property
    def midtop(self) -> (int, int): return (self.x + self.w // 2, self.y)
    @midtop.setter
    def midtop(self, v):
        self.x = int(v[0]) - self.w // 2
        self.y = int(v[1])
    @property
    def midleft(self) -> (int, int): return (self.x, self.y + self.h // 2)
    @midleft.setter
    def midleft(self, v):
        self.x = int(v[0])
        self.y = int(v[1]) - self.h // 2
    @property
    def midbottom(self) -> (int, int): return (self.x + self.w // 2, self.y + self.h)
    @midbottom.setter
    def midbottom(self, v):
        self.x = int(v[0]) - self.w // 2
        self.y = int(v[1]) - self.h
    @property
    def midright(self) -> (int, int): return (self.x + self.w, self.y + self.h // 2)
    @midright.setter
    def midright(self, v):
        self.x = int(v[0]) - self.w
        self.y = int(v[1]) - self.h // 2
    @property
    def center(self) -> (int, int): return (self.x + self.w // 2, self.y + self.h // 2)
    @center.setter
    def center(self, v):
        self.x = int(v[0]) - self.w // 2
        self.y = int(v[1]) - self.h // 2
    @property
    def size(self) -> (int, int): return (self.w, self.h)
    @size.setter
    def size(self, v):
        self.w = int(v[0])
        self.h = int(v[1])

    # Methods ending in _ip change the rectangle itself ("in place"), the others give a new one
    def copy(self) -> Rect: return Rect(self.x, self.y, self.w, self.h)
    def update(self, left, top=None, width=None, height=None):
        r = Rect(left, top, width, height)
        self.x, self.y, self.w, self.h = r.x, r.y, r.w, r.h
    def _set(self, r: Rect): self.x, self.y, self.w, self.h = r.x, r.y, r.w, r.h
    def move(self, x, y=None) -> Rect:
        r = self.copy()
        r.move_ip(x, y)
        return r
    def move_ip(self, x, y=None):
        if y is None:
            self.x += int(x[0])
            self.y += int(x[1])
        else:
            self.x += int(x)
            self.y += int(y)
    # Bigger by x and y, around the same middle
    def inflate(self, x, y=None) -> Rect:
        r = self.copy()
        r.inflate_ip(x, y)
        return r
    def inflate_ip(self, x, y=None):
        if y is None: a, b = int(x[0]), int(x[1])
        else: a, b = int(x), int(y)
        self.x -= int(a / 2)
        self.y -= int(b / 2)
        self.w += a
        self.h += b
    def scale_by(self, x: float, y: float? = None) -> Rect:
        r = self.copy()
        r.scale_by_ip(x, y)
        return r
    def scale_by_ip(self, x: float, y: float? = None):
        c = self.center
        self.w = int(self.w * abs(x))
        self.h = int(self.h * abs(y ?? x))
        self.center = c
    # Moved so that it lies inside of the other one, or in its middle if it is too big
    def clamp(self, rect) -> Rect:
        r = self.copy()
        r.clamp_ip(rect)
        return r
    def clamp_ip(self, rect):
        o = rect_of(rect)
        if self.w >= o.w: self.x = o.x + o.w // 2 - self.w // 2
        elif self.x < o.x: self.x = o.x
        elif self.x + self.w > o.x + o.w: self.x = o.x + o.w - self.w
        if self.h >= o.h: self.y = o.y + o.h // 2 - self.h // 2
        elif self.y < o.y: self.y = o.y
        elif self.y + self.h > o.y + o.h: self.y = o.y + o.h - self.h
    # What two rectangles have in common; empty when they do not collide
    def clip(self, rect) -> Rect:
        o = rect_of(rect)
        x, y = max(self.x, o.x), max(self.y, o.y)
        w, h = min(self.x + self.w, o.x + o.w) - x, min(self.y + self.h, o.y + o.h) - y
        if w < 0 or h < 0: return Rect(self.x, self.y, 0, 0)
        return Rect(x, y, w, h)
    # The part of a line inside of the rectangle: ((x1, y1), (x2, y2)), or () in Python; here None when it misses
    def clipline(self, a, b=None, c=None, d=None) -> ((int, int), (int, int))?:
        if d is not None: x1, y1, x2, y2 = float(a), float(b), float(c), float(d)
        elif b is not None: x1, y1, x2, y2 = float(a[0]), float(a[1]), float(b[0]), float(b[1])
        else: x1, y1, x2, y2 = float(a[0][0]), float(a[0][1]), float(a[1][0]), float(a[1][1])
        r = self.copy()
        r.normalize()
        if r.w == 0 or r.h == 0: return None
        dx, dy = x2 - x1, y2 - y1
        t0, t1 = 0.0, 1.0
        for p, q in ((-dx, x1 - r.x), (dx, r.x + r.w - 1 - x1), (-dy, y1 - r.y), (dy, r.y + r.h - 1 - y1)):
            if p == 0.0:
                if q < 0: return None
            elif p < 0: t0 = max(t0, q / p)
            else: t1 = min(t1, q / p)
        if t0 > t1: return None
        return ((round(x1 + t0 * dx), round(y1 + t0 * dy)), (round(x1 + t1 * dx), round(y1 + t1 * dy)))
    # The smallest one around both
    def union(self, rect) -> Rect:
        o = rect_of(rect)
        x, y = min(self.x, o.x), min(self.y, o.y)
        return Rect(x, y, max(self.x + self.w, o.x + o.w) - x, max(self.y + self.h, o.y + o.h) - y)
    def union_ip(self, rect): self._set(self.union(rect))
    def unionall(self, rects) -> Rect:
        r = self.copy()
        for o in rects: r._set(r.union(o))
        return r
    def unionall_ip(self, rects): self._set(self.unionall(rects))
    # As big as possible inside of the other one, with the same proportions
    def fit(self, rect) -> Rect:
        o = rect_of(rect)
        k = max(self.w / o.w, self.h / o.h)
        w, h = int(self.w / k), int(self.h / k)
        return Rect(o.x + (o.w - w) // 2, o.y + (o.h - h) // 2, w, h)
    # The same area without a negative width or height
    def normalize(self):
        if self.w < 0:
            self.x += self.w
            self.w = -self.w
        if self.h < 0:
            self.y += self.h
            self.h = -self.h

    def contains(self, rect) -> bool:
        o = rect_of(rect)
        return self.x <= o.x and self.y <= o.y and self.x + self.w >= o.x + o.w and self.y + self.h >= o.y + o.h and self.x + self.w > o.x and self.y + self.h > o.y
    def collidepoint(self, x, y=None) -> bool:
        if y is None: return self.x <= x[0] < self.x + self.w and self.y <= x[1] < self.y + self.h
        else: return self.x <= x < self.x + self.w and self.y <= y < self.y + self.h
    def colliderect(self, rect) -> bool:
        o = rect_of(rect)
        if self.w == 0 or self.h == 0 or o.w == 0 or o.h == 0: return False
        return min(self.x, self.x + self.w) < max(o.x, o.x + o.w) and min(self.y, self.y + self.h) < max(o.y, o.y + o.h) and max(self.x, self.x + self.w) > min(o.x, o.x + o.w) and max(self.y, self.y + self.h) > min(o.y, o.y + o.h)
    # Number of the first rectangle in a list that collides, or -1; the numbers of all
    def collidelist(self, rects) -> int:
        for i, r in enumerate(rects):
            if self.colliderect(r): return i
        return -1
    def collidelistall(self, rects) -> list[int]: return [i for i, r in enumerate(rects) if self.colliderect(r)]
    # The same for objects with a field `rect`, or with a function that gives the rectangle of an object
    def collideobjects(self, objects, key=None):
        for o in objects:
            if key is None:
                if self.colliderect(o): return o
            else:
                if self.colliderect(key(o)): return o
        return None
    def collideobjectsall(self, objects, key=None):
        if key is None: return [o for o in objects if self.colliderect(o)]
        else: return [o for o in objects if self.colliderect(key(o))]
    # The first entry of a dict whose value collides: (key, rectangle), or None
    def collidedict(self, rects):
        for k, r in rects.items():
            if self.colliderect(r): return (k, r)
        return None
    def collidedictall(self, rects): return [(k, r) for k, r in rects.items() if self.colliderect(r)]
