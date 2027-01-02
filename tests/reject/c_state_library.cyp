# error: data race: spawned code calls a part of the library that belongs to one thread
# The names of the fonts are looked up in a table that is there once.
from pygame import font
def work() -> int: return len(font.get_fonts())
def main():
    t = spawn work()
    print(len(font.get_fonts()) >= 0, t.join() >= 0)
main()
