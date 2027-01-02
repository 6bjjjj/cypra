# error: data race
# what is printed goes to one place for the whole program: the text of one task would get the lines of the others
import io, contextlib
def work(i: int) -> str:
    b = io.StringIO()
    with contextlib.redirect_stdout(b): print(i)
    return b.getvalue()
t = [spawn work(i) for i in range(4)]
print([x.join() for x in t])
