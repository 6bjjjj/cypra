# 2,000 sprites with soft edges on surfaces, without the graphics card.
#     cypra run sprites.cyp          measures 300 frames in a hidden window; with --show in a visible one
import random, sys
import pygame
show = "--show" in sys.argv
screen = pygame.display.set_mode((1280, 720), 0 if show else pygame.HIDDEN)
ball = pygame.Surface((32, 32), pygame.SRCALPHA)
pygame.draw.aacircle(ball, "tomato", (16, 16), 14)
pygame.draw.aacircle(ball, "white", (12, 11), 4)
random.seed(2)
class Ball(pygame.sprite.Sprite):
    speed: pygame.Vector2
    def __init__(self):
        super().__init__()
        self.image = ball
        self.rect = ball.get_rect(topleft=(random.randrange(1240), random.randrange(680)))
        self.speed = pygame.Vector2(random.choice([-3, -2, -1, 1, 2, 3]), random.choice([-3, -2, -1, 1, 2, 3]))
    def update(self, dt: float = 0.0):
        self.rect.move_ip(self.speed)
        if self.rect.left < 0 or self.rect.right > 1280: self.speed.x = -self.speed.x
        if self.rect.top < 0 or self.rect.bottom > 720: self.speed.y = -self.speed.y
balls = pygame.sprite.Group()
for i in range(2000): balls.add(Ball())
clock = pygame.time.Clock()
clock.tick()
worst = 0.0
times: list[float] = []
for frame in range(300):
    pygame.event.pump()
    screen.fill((20, 24, 40))
    balls.update()
    balls.draw(screen)
    pygame.display.flip()
    clock.tick()
    times.append(clock.dt * 1000)
times.sort()
print(f"2000 sprites: middle {times[150]:.2f} ms per frame, 1% slowest {times[297]:.2f} ms")
pygame.image.save(screen, "sprites.png")
