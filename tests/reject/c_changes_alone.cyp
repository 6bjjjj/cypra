# error: 'changes' belongs after 'threadsafe'
extern "string.h" def memset(a: ptr, value: i32, n: int) -> ptr changes a
