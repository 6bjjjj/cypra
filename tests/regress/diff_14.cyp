# expected (Python): ['a  b', 'c'] [' x', 'y'] [' a b']   -- actual: ['a b', 'c'] ['x', 'y'] ['a b']
# std/prelude.cyp _str_rsplit re-joins the head with one space, so the original white space is lost
print("a  b c".rsplit(None, 1), " x y ".rsplit(None, 1), " a b".rsplit(None, 0))
