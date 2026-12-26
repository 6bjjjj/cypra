# HANG: a sort key function that appends to the list being sorted never ends (keys are computed over the live, growing list; memory grows).
# expected: ValueError: list modified during sort (as when the key function calls xs.clear()).   actual: endless loop
xs = [3, 1, 2]
def key(x: int) -> int:
    xs.append(x)
    return -x
xs.sort(key=key)
print(len(xs))
