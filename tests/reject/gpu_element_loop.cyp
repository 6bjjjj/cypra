# error: data race
# every round changes one of the same eight elements: an array of the module gpu is no different from a list
import gpu
def main():
    a = gpu.zeros(8, i32)
    parallel for i in range(1000): a[i % 8] += 1
    print(a)
main()
