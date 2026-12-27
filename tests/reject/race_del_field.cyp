# error: data race
class C:
    def __init__(self): self.x = 0
def main():
    c = C()
    parallel for i in range(64):
        try: del c.x
        except AttributeError: pass
main()
