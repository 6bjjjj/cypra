# expected: x b   -- actual: C compiler error "invalid type argument of '->' (have 'CyStr')"
# truthiness of a string literal emits &cy_empty_str->len / &cy_ascii[97]->len without parentheses
print("" or "x", "a" and "b")
