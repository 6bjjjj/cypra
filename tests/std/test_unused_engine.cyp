# A class of the library that a program only names (the engine of the mixer) while the constants of its module are used elsewhere
import pygame
class Ball(pygame.sprite.Sprite):
    def __init__(self):
        super().__init__()
        self.rect = pygame.Rect(0, 0, 3, 3)
test "a group without the mixer":
    group = pygame.sprite.Group[Ball]()
    group.add(Ball())
    assert len(group) == 1
