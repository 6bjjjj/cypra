# expected (Python): ['k0', 'v0', 'k1', 'v1']   -- actual: ['v0', 'k0', 'v1', 'k1']
# a dict comprehension evaluates the value before the key (dict literals are right)
log: list[str] = []
def t(s, v):
    log.append(s + str(v))
    return v
d = {t("k", i): t("v", i) for i in range(2)}
print(log)
