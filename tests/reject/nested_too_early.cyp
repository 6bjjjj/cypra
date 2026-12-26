# error: 'show' uses 'x', which has no value yet here
def main():
    def show(): print(x)
    show()
    x = 5
main()
