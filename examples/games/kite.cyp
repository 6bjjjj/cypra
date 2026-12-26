# Kite: a small game in the manner of pygame. Fly the kite through the storm, collect the sparks and keep away from the clouds.
#
#     cypra run kite.cyp                     arrows or WASD (or the mouse button) to fly, P pauses, F11 full screen, Esc ends
#     cypra run kite.cyp --shot out.png      plays by itself without a window for some seconds and saves a picture
import math, random, sys
import pygame

W, H = 960, 600
NIGHT, DEEP = pygame.Color("#101830"), pygame.Color("#2a3f6f")

def make_background() -> pygame.Surface:
    s = pygame.Surface((W, H))
    for y in range(H): pygame.draw.line(s, NIGHT.lerp(DEEP, y / H), (0, y), (W, y))
    r = random.Random(4)
    for i in range(140):
        v = r.randint(60, 200)
        pygame.draw.circle(s, (v, v, min(v + 40, 255)), (r.randrange(W), r.randrange(H * 3 // 4)), r.choice([1, 1, 1, 2]))
    for layer, (color, height) in enumerate([("#1b2a4d", 170), ("#142040", 110), ("#0d1630", 60)]):
        hills = [(0, H)] + [(x, H - height - int(30 * math.sin(x * 0.008 * (layer + 1) + layer * 2) + 14 * math.sin(x * 0.03 + layer))) for x in range(0, W + 20, 10)] + [(W, H)]
        pygame.draw.polygon(s, color, hills)
    return s
def make_kite() -> pygame.Surface:
    s = pygame.Surface((56, 56), pygame.SRCALPHA)
    a, b, c, d, m = (28, 2), (52, 24), (28, 54), (4, 24), (28, 24)
    for color, points in [("tomato", [a, b, m]), ("gold", [b, c, m]), ("tomato", [c, d, m]), ("gold", [d, a, m])]: pygame.draw.polygon(s, color, points)
    pygame.draw.aalines(s, "white", True, [a, b, c, d])
    return s
def make_cloud(size: int) -> pygame.Surface:
    s = pygame.Surface((size, size * 3 // 5), pygame.SRCALPHA)
    r = random.Random(size)
    for shade, dy in [("#39415e", 6), ("#5a6485", 0)]:
        for i in range(7):
            x = int(size * (0.17 + 0.11 * i))
            pygame.draw.circle(s, shade, (x, size * 3 // 10 + dy + r.randint(-3, 3) + abs(i - 3) * size // 40), int(size * (0.09 + 0.12 * math.sin(math.pi * (i + 1) / 8))))
    return pygame.transform.gaussian_blur(s, 2)
def make_spark() -> pygame.Surface:
    s = pygame.Surface((26, 26), pygame.SRCALPHA)
    for r in range(13, 3, -1): pygame.draw.circle(s, (255, 230, 120, 20 + (13 - r) * 12), (13, 13), r)
    pygame.draw.polygon(s, "white", [(15, 3), (7, 14), (13, 14), (10, 23), (19, 11), (13, 11)])
    return s

class Kite(pygame.sprite.Sprite):
    pos: pygame.Vector2
    speed: pygame.Vector2
    safe: float = 0.0                       # seconds without harm after a hit
    def __init__(self, picture: pygame.Surface):
        super().__init__()
        self.picture = picture
        self.pos = pygame.Vector2(W / 4, H / 2)
        self.speed = pygame.Vector2()
        self.turn(0.0)
    def turn(self, angle: float):
        self.image = pygame.transform.rotozoom(self.picture, angle, 1.0)
        self.rect = self.image.get_rect(center=self.pos)
    def fly(self, wish: pygame.Vector2, dt: float):
        self.speed += (wish * 420 - self.speed) * min(dt * 5, 1.0)
        self.pos += self.speed * dt
        self.pos = pygame.Vector2(pygame.math.clamp(self.pos.x, 30, W - 30), pygame.math.clamp(self.pos.y, 30, H - 40))
        self.safe = max(self.safe - dt, 0.0)
        self.turn(-self.speed.x * 0.05 - self.speed.y * 0.04)
class Drifting(pygame.sprite.Sprite):
    x: float
    y: float
    speed: float
    sway: float
    age: float = 0.0
    def __init__(self, picture: pygame.Surface, y: float, speed: float, sway: float):
        super().__init__()
        self.image = picture
        self.x = float(W + picture.get_width() // 2)
        self.y = y
        self.speed = speed
        self.sway = sway
        self.rect = picture.get_rect(center=(self.x, self.y))
    def update(self, dt: float = 0.0):
        self.age += dt
        self.x -= self.speed * dt
        self.rect.center = (int(self.x), int(self.y + self.sway * math.sin(self.age * 2)))
        if self.rect.right < 0: self.kill()
struct Bit:                                 # a glowing dot of a collected spark
    pos: pygame.Vector2
    speed: pygame.Vector2
    left: float

class Game:
    def __init__(self, screen: pygame.Surface):
        self.screen = screen
        self.background = make_background()
        self.rain = [(random.randrange(W), random.randrange(H), random.uniform(0.6, 1.4)) for i in range(90)]
        self.clouds_seen = [make_cloud(s) for s in (90, 120, 160, 200)]
        self.spark = make_spark()
        self.kite = Kite(make_kite())
        self.clouds = pygame.sprite.Group()
        self.sparks = pygame.sprite.Group()
        self.bits: list[Bit] = []
        self.big = pygame.font.SysFont("segoeui", 54, bold=True)
        self.small = pygame.font.SysFont("segoeui", 24)
        self.dots = pygame.font.Font("pixel", 24)
        self.score = 0
        self.best = 0
        self.lives = 3
        self.time = 0.0
        self.next_cloud = 0.5
        self.next_spark = 0.2
        self.flash = 0.0
        self.state = "title"
        self.tail = [pygame.Vector2(self.kite.pos)] * 14
    def start(self):
        self.score, self.lives, self.time = 0, 3, 0.0
        self.clouds.empty()
        self.sparks.empty()
        self.kite.pos = pygame.Vector2(W / 4, H / 2)
        self.kite.speed = pygame.Vector2()
        self.state = "play"
    def step(self, wish: pygame.Vector2, dt: float):
        self.time += dt
        self.flash = max(self.flash - dt * 3, 0.0)
        self.kite.fly(wish, dt)
        self.next_cloud -= dt
        self.next_spark -= dt
        hard = min(self.time / 60, 1.0)
        if self.next_cloud <= 0:
            self.clouds.add(Drifting(random.choice(self.clouds_seen), random.uniform(40, H - 120), random.uniform(120, 200) + 160 * hard, random.uniform(0, 30)))
            self.next_cloud = random.uniform(0.7, 1.3) - 0.5 * hard
        if self.next_spark <= 0:
            self.sparks.add(Drifting(self.spark, random.uniform(40, H - 90), random.uniform(140, 260), random.uniform(10, 60)))
            self.next_spark = random.uniform(0.3, 0.8)
        self.clouds.update(dt)
        self.sparks.update(dt)
        for s in pygame.sprite.spritecollide(self.kite, self.sparks, True, pygame.sprite.collide_mask):
            self.score += 10
            for i in range(14): self.bits.append(Bit(pygame.Vector2(s.rect.center), pygame.Vector2(random.uniform(40, 190), 0).rotate(random.uniform(0, 360)), 0.6))
        if self.kite.safe == 0.0 and pygame.sprite.spritecollideany(self.kite, self.clouds, pygame.sprite.collide_mask) is not None:
            self.lives -= 1
            self.kite.safe = 1.5
            self.flash = 1.0
            if self.lives == 0:
                self.best = max(self.best, self.score)
                self.state = "over"
        for i in range(len(self.bits)):
            self.bits[i].pos += self.bits[i].speed * dt
            self.bits[i].left -= dt
        self.bits = [b for b in self.bits if b.left > 0]
        # the tail follows, each knot at most 9 pixels behind the one before
        self.tail[0] = self.kite.pos + pygame.Vector2(0, 26)
        for i in range(1, len(self.tail)):
            to = self.tail[i] + pygame.Vector2(-30 * dt, 40 * dt + math.sin(self.time * 6 + i) * 0.4) - self.tail[i - 1]
            self.tail[i] = self.tail[i - 1] + (to if to.length() <= 9 else to.normalize() * 9)
    def text(self, font: pygame.font.Font, text: str, color: str, center: (int, int)):
        shade = font.render(text, True, "black")
        shade.set_alpha(140)
        s = font.render(text, True, color)
        r = s.get_rect(center=center)
        self.screen.blit(shade, r.move(2, 3))
        self.screen.blit(s, r)
    def draw(self):
        screen = self.screen
        screen.blit(self.background, (0, 0))
        for x, y, k in self.rain:
            fall = int((y + self.time * 500 * k) % (H + 40)) - 20
            pygame.draw.line(screen, "#4a5f8f", (x, fall), (x - 3, fall + int(14 * k)))
        self.clouds.draw(screen)
        self.sparks.draw(screen)
        pygame.draw.aalines(screen, "white", False, self.tail)
        for i in range(2, len(self.tail), 3): pygame.draw.circle(screen, "gold" if i % 2 else "tomato", self.tail[i], 4)
        if self.kite.safe == 0.0 or int(self.kite.safe * 12) % 2 == 0: screen.blit(self.kite.image, self.kite.rect)
        for b in self.bits: pygame.draw.circle(screen, pygame.Color("gold").lerp("tomato", 1 - b.left / 0.6), b.pos, 1 + int(5 * b.left))
        if self.flash > 0:
            screen.fill((int(90 * self.flash), int(90 * self.flash), int(120 * self.flash)), None, pygame.BLEND_ADD)
        screen.blit(self.dots.render(f"SCORE {self.score:05d}", False, "white"), (16, 14))
        for i in range(self.lives): screen.blit(pygame.transform.smoothscale(self.kite.picture, (24, 24)), (W - 36 - i * 30, 12))
        if self.state != "play":
            veil = pygame.Surface((W, H), pygame.SRCALPHA)
            veil.fill((8, 12, 28, 130))
            screen.blit(veil, (0, 0))
        if self.state == "title":
            self.text(self.big, "Kite in the Storm", "gold", (W // 2, H // 2 - 50))
            self.text(self.small, "Collect the sparks and keep away from the clouds  ·  Space: start", "white", (W // 2, H // 2 + 30))
        elif self.state == "over":
            self.text(self.big, "Game over", "tomato", (W // 2, H // 2 - 60))
            self.text(self.small, f"Score {self.score}  ·  Best {self.best}  ·  Space: again", "white", (W // 2, H // 2 + 20))
        elif self.state == "pause": self.text(self.big, "Pause", "white", (W // 2, H // 2 - 20))

# For the picture: towards the nearest spark, away from the clouds
def autopilot(g: Game) -> pygame.Vector2:
    wish = pygame.Vector2((W / 3 - g.kite.pos.x) / 200, (H / 2 - g.kite.pos.y) / 300)
    for s in g.sparks:
        d = pygame.Vector2(s.rect.center) - g.kite.pos
        if d.length() > 1: wish += d.normalize() * (90 / (30 + d.length()))
    for c in g.clouds:
        d = g.kite.pos - pygame.Vector2(c.rect.center)
        if 1 < d.length() < 230: wish += d.normalize() * (230 / d.length())
    return wish.normalize() if wish.length() > 1 else wish

def main():
    shot = sys.argv[sys.argv.index("--shot") + 1] if "--shot" in sys.argv else ""
    pygame.init()
    pygame.display.set_caption("Kite in the Storm")
    screen = pygame.display.set_mode((W, H), pygame.HIDDEN if shot else pygame.SCALED | pygame.RESIZABLE)
    pygame.display.set_icon(make_kite())
    if shot: random.seed(3)
    game = Game(screen)
    clock = pygame.time.Clock()
    frames = 0
    slowest = work = 0.0
    if shot: game.start()
    while True:
        for e in pygame.event.get():
            if e.type == pygame.QUIT: return
            if e.type == pygame.KEYDOWN and not shot:
                if e.key == pygame.K_ESCAPE: return
                if e.key == pygame.K_F11: pygame.display.toggle_fullscreen()
                if e.key == pygame.K_p and game.state in ("play", "pause"): game.state = "pause" if game.state == "play" else "play"
                if e.key == pygame.K_SPACE and game.state in ("title", "over"): game.start()
        keys = pygame.key.get_pressed()
        wish = pygame.Vector2(int(keys[pygame.K_RIGHT] or keys[pygame.K_d]) - int(keys[pygame.K_LEFT] or keys[pygame.K_a]), int(keys[pygame.K_DOWN] or keys[pygame.K_s]) - int(keys[pygame.K_UP] or keys[pygame.K_w]))
        if pygame.mouse.get_pressed()[0]:
            d = pygame.Vector2(pygame.mouse.get_pos()) - game.kite.pos
            if d.length() > 12: wish = d.normalize()
        elif wish.length() > 1: wish = wish.normalize()
        if shot: wish = autopilot(game)
        t = pygame.time.Clock()
        if game.state == "play": game.step(wish, 1 / 60 if shot else min(clock.dt, 0.05))
        game.draw()
        pygame.display.flip()
        t.tick()
        work += t.dt
        slowest = max(slowest, t.dt)
        frames += 1
        if shot and frames == 800:
            print(f"{frames} frames, {work / frames * 1000:.2f} ms each, the slowest {slowest * 1000:.2f} ms, score {game.score}")
            pygame.image.save(screen, shot)
            game.state = "title"
            game.draw()
            pygame.image.save(screen, shot.replace(".png", "_title.png"))
            return
        if not shot: clock.tick(120)
main()
pygame.quit()
