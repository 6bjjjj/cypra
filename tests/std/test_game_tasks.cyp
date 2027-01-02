# pygame.time in several threads
import pygame, time
def loader(n: int) -> int:
    for i in range(n): pygame.time.wait(3)
    return n
test "pauses in several threads":
    begin = time.time()
    t = [spawn loader(20) for i in range(4)]
    for i in range(12): pygame.time.wait(5)
    assert [x.join() for x in t] == [20] * 4 and time.time() - begin < 5
    ticks = [0] * 50
    parallel for i in range(50): ticks[i] = pygame.time.get_ticks()
    assert max(ticks) - min(ticks) < 1000
