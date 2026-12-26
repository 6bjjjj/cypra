# BAD MESSAGE: 'x++' should give "Cypra has no ++ or --, use 'x += 1'" (the code for it in parser.rs expr_statement is unreachable)
# actual: error: expected an expression but found end of line
x = 1
x++
