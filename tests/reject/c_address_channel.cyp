# error: the address of a list cannot be sent to another thread
# a channel leads to another thread, too
def main():
    c: Channel[ptr] = Channel(4)
    xs = [1, 2, 3]
    c.send(xs)
main()
