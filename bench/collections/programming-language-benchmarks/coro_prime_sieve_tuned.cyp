# a chain of calls, the state in a list
import sys

# Every prime has a stage that asks the one before it for numbers and hands on what it does not divide. The first element of `stages` belongs to
# the source of the numbers: the last one that it gave. Without coroutines: asking is a call, answering is its result. @inline lets the C compiler
# put several stages into one function, which halves the time.
@inline
def pull(stages: list[u32], k: int) -> u32:
    if k == 0:
        stages[0] += 1
        return stages[0]
    while True:
        i = pull(stages, k - 1)
        if i % stages[k] != 0: return i

def main():
    stages: list[u32] = [1]
    for _ in range(int(sys.argv[1])):
        prime = pull(stages, len(stages) - 1)
        print(prime)
        stages.append(prime)
main()
