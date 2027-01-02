# error: data race: this array is written by other iterations of the parallel loop
# the loop variable must stand at the same place
import gpu
def main():
    a = gpu.zeros((4, 4))
    parallel for i in range(4): a[i, 0] = a[0, i] + f32(1)
    print(a.tolist())
main()
