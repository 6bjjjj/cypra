# SAFE CODE REJECTED: out[i] with a stepped range, a row of a matrix, a field of self.
# expected: accepted, as with range(1, 9): every iteration writes its own element
# happens:  "data race: changing an object that other threads can see", with the hint to write to 'out[i]' at the loop index
ys = [0] * 10
parallel for i in range(0, 10, 2): ys[i] = i
print(ys)
