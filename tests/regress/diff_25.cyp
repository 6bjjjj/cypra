# expected (Python): 0 / 2 / 4   -- actual: never ends (map() and filter() over a generator are run to the end before the loop starts)
# SPEC 13: only "outside a for" do map/filter/zip/enumerate return lists; zip and enumerate are lazy here, map and filter are not.
def nat():
    i = 0
    while True:
        yield i
        i += 1
for v in map(lambda q: q * 2, nat()):
    if v > 5: break
    print(v)
