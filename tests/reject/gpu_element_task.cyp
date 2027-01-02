# error: spawned code uses the global variable 'a', which other threads may change
import gpu
a = gpu.zeros(1000)
def total() -> float:
    s = 0.0
    for i in range(len(a)): s += a[i]
    return s
def main():
    t = spawn total()
    for i in range(1000): a[i] += 1
    print(t.join())
main()
