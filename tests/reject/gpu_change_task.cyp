# error: spawned code uses the global variable 'a', which other threads may change
# the module changes it, in a function of its own
import gpu
a = gpu.zeros(1000)
def total() -> float: return sum(a.tolist())
def main():
    t = spawn total()
    a.fill(f32(2))
    print(t.join())
main()
