# windows only: pygame with a hidden window and silent sound: surfaces, text, events, music at volume 0, the window made anew now and then.
import time, os
END = time.monotonic() + float(os.environ.get("SOAK", "5"))
def go() -> bool: return time.monotonic() < END

import pygame, math
def main():
    pygame.init()
    pygame.mixer.init()
    screen = pygame.display.set_mode((640, 360), pygame.HIDDEN)
    font = pygame.font.SysFont("arial", 20)
    rounds = 0
    while go():
        for e in pygame.event.get(): pass
        screen.fill((10, 20, rounds % 256))
        s = pygame.Surface((64, 64), pygame.SRCALPHA)
        pygame.draw.circle(s, (255, 0, 0, 128), (32, 32), 30)
        big = pygame.transform.scale(s, (100 + rounds % 50, 100))
        turned = pygame.transform.rotate(s, float(rounds % 360))
        for i in range(20): screen.blit(turned, (i * 30, int(100 + 50 * math.sin(i + rounds / 10))))
        screen.blit(big, (300, 200))
        screen.blit(font.render(f"round {rounds}", True, (255, 255, 255)), (10, 10))
        if rounds % 20 == 0:
            n = pygame.mixer.Sound(buffer=bytes(8000))
            n.set_volume(0.0)
            n.play()
        if rounds % 500 == 499:
            pygame.display.quit()
            screen = pygame.display.set_mode((640, 360), pygame.HIDDEN)
        pygame.display.flip()
        pygame.time.wait(1)
        rounds += 1
    pygame.quit()
    print("rounds", rounds)
