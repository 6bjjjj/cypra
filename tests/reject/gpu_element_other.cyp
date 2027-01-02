# error: data race: this array is written by other iterations of the parallel loop
# only the element of the round itself may be read
import gpu
def main():
    a = gpu.array([1.0, 2.0, 3.0, 4.0])
    parallel for i in range(4): a[i] = a[3 - i] + 1.0
    print(a.tolist())
main()
