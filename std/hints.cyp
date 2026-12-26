# Hints for the processor: they change how fast a program runs, never what it computes.
#
#     from hints import prefetch
#     prefetch(table, key & mask)          # as soon as the place is known...
#     ...                                  # (some other work)
#     value = table[key & mask]            # ...so that the memory has answered when the value is needed
#
# This pays for lists that are much larger than the caches (some MB) and are read at places that jump around, when the place is known at
# least some 50 ns before. Reading a list from one end to the other needs no hint: processors see that themselves. Neither does a loop whose next
# places follow from a list or a counter, such as `for i in order: total += table[i]`: there the compiler does it.

# Tells the memory that xs[i] will be needed soon. An index outside of the list is ignored.
@inline
def prefetch(xs, i: int) -> None:
    __prefetch(xs, i)
