# error: data race
g = 5
def drop() -> int:
    global g
    try:
        del g
        return 1
    except NameError: return 0
def main():
    done = 0
    parallel for i in range(1000): done += drop()
    print(done)
main()
