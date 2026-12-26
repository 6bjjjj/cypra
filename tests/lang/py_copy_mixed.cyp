import copy
x = {'a': [1, {'b': 3}], 'n': None, 't': 'x'}
y = copy.copy(x)
z = copy.deepcopy(x)
x['a'][1]['b'] = 9
x['a'].append('new')
x['k'] = 1
print(x, y, z)
print(y['a'] is x['a'], z['a'] is x['a'])
l = [1, 'a', [2, 'b'], {'q': [1, 2]}]
m = copy.copy(l)
n = copy.deepcopy(l)
l[2].append(3)
print(l, m, n)
s = [2, 'b']
w = {'p': s, 'q': s, 'r': 1}
v = copy.deepcopy(w)
v['p'].append(7)
print(v, w)
print(x.pop('k'), x.pop('zz', None), l.pop(), l.pop(0), l.index('a'), l.count('a'))
c = x.copy()
c.update({'z': 1.5})
print(c, x, c.setdefault('z', 3), c.setdefault('y', 'n'))
c.clear()
print(c, len(c))
