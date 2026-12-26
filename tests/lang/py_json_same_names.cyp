# json.loads(): objects of one kind one after another, whose names are expected where the object before had them, and all that breaks the row
import json

def show(text: str):
    try: print(json.loads(text))
    except json.JSONDecodeError as e: print(e)

rows = [
    '[{"a": 1, "b": 2}, {"a": 3, "b": 4}, {"b": 5, "a": 6}, {"a": 7}, {"a": 8, "b": 9, "c": 10}, {}, {"a": 11, "b": 12}]',
    '[{"a": 1, "a": 2, "b": 3}, {"a": 4, "a": 5, "b": 6}, {"b": 1, "b": 2, "b": 3}]',
    '[{"ab": 1}, {"a": 2}, {"abc": 3}, {"ab" : 4}, {"ab"\n:\t5}, {"": 6}, {"": 7}, {"ab": 8}]',
    '[{"a": {"a": {"a": 1, "b": [1, {"a": 2}]}, "b": 3}, "b": []}, {"a": {"a": {"a": 4, "b": [5, {"a": 6}]}, "b": 7}, "b": {}}]',
    '[{"x\\"y": 1, "z": 2}, {"x\\"y": 3, "z": 4}, {"x": 5}]',
    '[{"\\u0061": 1}, {"a": 2}, {"\\u0061": 3}, {"\\\\": 4}, {"\\\\": 5}]',
    '[{"a name of more than sixteen letters": 1, "b": 2}, {"a name of more than sixteen letters": 3, "b": 4}, {"a name of more than sixteen lettera": 5}]',
    '[{"\u00e9t\u00e9": 1, "\U0001F600": 2}, {"\u00e9t\u00e9": 3, "\U0001F600": 4}, {"\u00e9t\u00e8": 5}, {"ete": 6}]',
    '{"k": [[], [[]], [{}, [{}]], [1, [2, [3, {"k": [4]}]]]], "l": {"k": {"l": {"k": null}}}, "m": [true, false, null, -0.0, 1e5, "x"]}',
    '[1, 2, [3, [4, 5], 6, [7, 8, [9]], 10], 11]', '[]', '{}', ' [ ] ', ' { } ', '7', '"a"', '[[[[[[]]]]]]',
    # wrong ones: the same words at the same place
    '[{"a": 1}, {"a" 2}]', '[{"a": 1}, {"a', '[{"a": 1}, {"a"', '[{"a": 1}, {"a":', '[{"a": 1}, {"a": 2', '[{"a": 1}, {"a": 2,', '[{"a": 1}, {a": 2}]',
    '[{"a": 1}, {"a: 2}]', '[{"a": 1}, {"a"b": 2}]', '[{"x\\"y": 1}, {"x"y": 2}]', '[{"a": 1}, {"a\n": 2}]', '[{"a": 1} {"a": 2}]', '[{"a": 1}, {"a": 2]', '[{"a": 1}, {"a": 2}', '[{"a": 1}, {"a": [1, 2}]',
    '[1, 2', '[1 2]', '[1, 2}', '{"a": 1}}', '[1]]', '[[1], [2], [3}', '{"a": {"b": 1}', '{', '[', '[{"a": 1}, {', '[{"a": 1}, {,', '',
]
for text in rows: show(text)

# many objects with 1 to 12 names, twice in the same order, then in another one
for n in range(1, 13):
    one = ", ".join([f'"name {k}": [{k}, "{k}"]' for k in range(n)])
    back = ", ".join([f'"name {n - k}": {{"name {k}": {k}}}' for k in range(n)])
    data = json.loads("[" + ", ".join([f"{{{one}}}", f"{{{one}}}", f"{{{back}}}", f"{{{one}}}"]) + "]")
    print(n, data[0] == data[1], data[1] == data[3], data[1] == data[2], len(data[2]))
    print(data[1], data[2])
    data[1]["name 0"] = 5
    data[1]["more"] = data[2]
    print(data[1], data[0]["name 0"])

depth = 300
deep = json.loads('{"a": [' * depth + "1" + "]}" * depth)
for _ in range(depth): deep = deep["a"][0]
print(deep)
