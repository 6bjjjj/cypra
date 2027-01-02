# The computer and system that the program runs on, like Python's platform.
#
#     import platform
#     print(platform.system(), platform.release(), platform.machine(), platform.node(), platform.platform())
#
# python_version() is the version of Python whose results Cypra follows. uname() has the fields system, node, release, version, machine.

extern def cys_platform() -> str threadsafe
extern def cys_hostname() -> str threadsafe
extern def cys_os_version() -> str threadsafe
extern def cys_machine() -> str threadsafe
extern def cys_getenv(name: str) -> str? threadsafe

def system() -> str: return {"windows": "Windows", "macos": "Darwin"}.get(cys_platform(), "Linux")
def node() -> str: return cys_hostname()
def release() -> str:
    v = cys_os_version()
    if cys_platform() != "windows": return v
    p = v.split(".")
    return "11" if len(p) == 3 and p[0] == "10" and int(p[2]) >= 22000 else p[0]
def version() -> str: return cys_os_version()
def machine() -> str: return cys_machine()
def processor() -> str: return cys_getenv("PROCESSOR_IDENTIFIER") ?? cys_machine() if cys_platform() == "windows" else cys_machine()
def architecture() -> (str, str): return ("64bit", "WindowsPE" if cys_platform() == "windows" else "ELF")
def platform(aliased: bool = False, terse: bool = False) -> str:
    if cys_platform() == "windows": return f"Windows-{release()}" + ("" if terse else f"-{version()}-SP0")
    return f"{system()}-{version()}" + ("" if terse else f"-{machine()}")
struct uname_result:
    system: str
    node: str
    release: str
    version: str
    machine: str
    @property
    def processor(self) -> str: return processor()
def uname() -> uname_result: return uname_result(system(), node(), release(), version(), machine())
def python_version() -> str: return "3.12.0"
def python_version_tuple() -> (str, str, str): return ("3", "12", "0")
def python_implementation() -> str: return "Cypra"
def python_compiler() -> str: return "GCC"
