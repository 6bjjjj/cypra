# The bits of st_mode, like Python's stat.
#
#     import os, stat
#     mode = os.stat("run.sh").st_mode
#     print(stat.S_ISDIR(mode), stat.filemode(mode), oct(stat.S_IMODE(mode)))

S_IFDIR = 0o040000
S_IFCHR = 0o020000
S_IFBLK = 0o060000
S_IFREG = 0o100000
S_IFIFO = 0o010000
S_IFLNK = 0o120000
S_IFSOCK = 0o140000
S_IFDOOR = 0
S_IFPORT = 0
S_IFWHT = 0
S_ISUID = 0o4000
S_ISGID = 0o2000
S_ISVTX = 0o1000
S_ENFMT = 0o2000
S_IREAD = 0o400
S_IWRITE = 0o200
S_IEXEC = 0o100
S_IRWXU = 0o700
S_IRUSR = 0o400
S_IWUSR = 0o200
S_IXUSR = 0o100
S_IRWXG = 0o070
S_IRGRP = 0o040
S_IWGRP = 0o020
S_IXGRP = 0o010
S_IRWXO = 0o007
S_IROTH = 0o004
S_IWOTH = 0o002
S_IXOTH = 0o001
ST_MODE = 0
ST_INO = 1
ST_DEV = 2
ST_NLINK = 3
ST_UID = 4
ST_GID = 5
ST_SIZE = 6
ST_ATIME = 7
ST_MTIME = 8
ST_CTIME = 9
FILE_ATTRIBUTE_READONLY = 1
FILE_ATTRIBUTE_HIDDEN = 2
FILE_ATTRIBUTE_SYSTEM = 4
FILE_ATTRIBUTE_DIRECTORY = 16
FILE_ATTRIBUTE_REPARSE_POINT = 1024
IO_REPARSE_TAG_SYMLINK = 0xA000000C
IO_REPARSE_TAG_MOUNT_POINT = 0xA0000003
IO_REPARSE_TAG_APPEXECLINK = 0x8000001B

# The rights without the kind of the file, and the kind without the rights
def S_IMODE(mode: int) -> int: return mode & 0o7777
def S_IFMT(mode: int) -> int: return mode & 0o170000
def S_ISDIR(mode: int) -> bool: return S_IFMT(mode) == S_IFDIR
def S_ISCHR(mode: int) -> bool: return S_IFMT(mode) == S_IFCHR
def S_ISBLK(mode: int) -> bool: return S_IFMT(mode) == S_IFBLK
def S_ISREG(mode: int) -> bool: return S_IFMT(mode) == S_IFREG
def S_ISFIFO(mode: int) -> bool: return S_IFMT(mode) == S_IFIFO
def S_ISLNK(mode: int) -> bool: return S_IFMT(mode) == S_IFLNK
def S_ISSOCK(mode: int) -> bool: return S_IFMT(mode) == S_IFSOCK
def S_ISDOOR(mode: int) -> bool: return False
def S_ISPORT(mode: int) -> bool: return False
def S_ISWHT(mode: int) -> bool: return False
# "-rwxr-xr-x"
def filemode(mode: int) -> str:
    kinds = {S_IFLNK: "l", S_IFSOCK: "s", S_IFREG: "-", S_IFBLK: "b", S_IFDIR: "d", S_IFCHR: "c", S_IFIFO: "p"}
    out = kinds.get(S_IFMT(mode), "?")
    for shift, special, letter in [(6, S_ISUID, "s"), (3, S_ISGID, "s"), (0, S_ISVTX, "t")]:
        bits = mode >> shift & 7
        out += ("r" if bits & 4 else "-") + ("w" if bits & 2 else "-")
        if mode & special: out += letter if bits & 1 else letter.upper()
        else: out += "x" if bits & 1 else "-"
    return out
