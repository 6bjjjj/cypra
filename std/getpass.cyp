# The name of the user, and passwords typed without showing them, like Python's getpass.
#
#     import getpass
#     print(getpass.getuser())
#     word = getpass.getpass("Password: ")

extern def cys_getenv(name: str) -> str? threadsafe
extern def cys_read_hidden(prompt: str) -> str threadsafe

class GetPassWarning(UserWarning): pass
def getuser() -> str:
    for n in ["LOGNAME", "USER", "LNAME", "USERNAME"]:
        v = cys_getenv(n)
        if v: return v
    raise OSError("No username set in the environment")
def getpass(prompt: str = "Password: ", stream=None) -> str: return cys_read_hidden(prompt)
