# Operating system functions for the standard library (`runtime/os.c`)

All functions use only `i64 f64 bool CyListStr* CyListU8*` and texts: a parameter is a `CyS`, a returned text
a `CyR`, of which `cy_s()` makes a `CyS` (text.h); "None" is `CY_S_NONE`. Failures raise with a NULL location: `OSError`,
`FileNotFoundError` for a missing path or program, `ValueError` for bad arguments. The texts are Python's, in English on every
system, for example `No such file or directory: 'x'`. Paths are UTF-8; Windows paths may be longer than 260 characters.
Nothing has to be linked besides kernel32 and the C library: `ws2_32.dll` and `bcryptprimitives.dll` are loaded at first use.
Every function may be called from any thread, except that on POSIX `cys_setenv` must not run at the same time as another
environment access.

| Signature | Meaning |
|---|---|
| `f64 cys_time_now(void)` | seconds since 1970-01-01 UTC, sub-microsecond resolution |
| `f64 cys_time_mono(void)` | monotonic seconds, for measuring durations |
| `i64 cys_time_ns(void)` | the same clock in nanoseconds |
| `void cys_sleep(f64 seconds)` | sleeps, accurate to about 1 ms or better; negative or NaN raises ValueError |
| `i64 cys_utc_offset(i64 unix)` | local time minus UTC in seconds at that moment, daylight saving included |
| `i64 cys_random_u64(void)` | 64 random bits from the system's CSPRNG (reinterpret as unsigned) |
| `CyR cys_getenv(CyS name)` | value of an environment variable, None when it is not set |
| `void cys_setenv(CyS name, CyS value)` | sets a variable; value None removes it |
| `CyListStr* cys_environ(void)` | names of all variables |
| `CyListStr* cys_args(void)` | command line; element 0 is the program |
| `CyR cys_cwd(void)` | current directory |
| `CyR cys_exe_path(void)` | path of the running program, or `""` |
| `i64 cys_cpu_count(bool all)` | logical processors: those that the process may use, or all; 0 when the system does not tell |
| `void cys_chdir(CyS path)` | changes it, for all threads |
| `i64 cys_pid(void)` | process id |
| `CyR cys_platform(void)` | `"windows"`, `"linux"` or `"macos"` |
| `void cys_exit_now(i64 code)` | ends the process without running or flushing anything |
| `bool cys_isatty(i64 fd)` | is 0 (stdin), 1 or 2 a terminal? |
| `i64 cys_ppid(void)`, `CyR cys_hostname(void)`, `CyR cys_machine(void)` | id of the parent process, name of the computer, `"AMD64"`, `"x86_64"` or `"arm64"` |
| `CyR cys_os_version(void)` | `"10.0.26200"` on Windows, `"6.8.0-45-generic"` on Linux |
| `void cys_capture_begin(void)`, `CyR cys_capture_end(void)` | what is printed in between is collected instead of written; may be nested |
| `CyR cys_read_hidden(CyS prompt)` | a line typed without showing it |
| `i64 cys_cpu_time(void)` | processor time of this process in nanoseconds |
| `i64 cys_disk(CyS path, bool free)` | bytes of the disk that holds the path, or those that may still be written |
| `void cys_chmod(CyS path, i64 mode)`, `bool cys_writable(CyS path)` | permissions as in `os.chmod`; Windows knows only read-only |
| `i64 cys_file_tell/seek/truncate(CyFile* f, ...)`, `CyListU8* cys_file_line(CyFile* f)`, `cys_file_name/mode/can/closed/isatty` | more methods of open files; the prelude names them |
| `bool cys_exists(CyS path)` | true for anything that exists; follows links; never raises for a missing path |
| `bool cys_isfile(CyS path)` | true for a regular file |
| `bool cys_isdir(CyS path)` | true for a directory |
| `i64 cys_filesize(CyS path)` | size in bytes |
| `f64 cys_mtime(CyS path)` | time of the last modification, unix seconds |
| `CyListStr* cys_listdir(CyS path)` | names in a directory without `.` and `..`, in the order of the system (sort if it matters) |
| `void cys_mkdir(CyS path, bool parents)` | makes a directory; with `parents` also the missing ones above it, and an existing directory is no error |
| `void cys_remove(CyS path)` | deletes a file |
| `void cys_rmdir(CyS path)` | deletes an empty directory |
| `void cys_rename(CyS from, CyS to, bool replace)` | renames or moves; an existing target file is replaced, on Windows only with `replace`, else it is an error |
| `i64 cys_stat(CyS path, bool follow, bool must, void* list)` | fills a list of 14 ints for `os.stat` and `os.lstat`; gives the number of the error, or 0; with `must` an error is raised |
| `CyS cys_readlink(CyS path)`, `void cys_link(CyS target, CyS path, bool symbolic, bool dir)` | where a link leads to; makes a link or a second name |
| `void cys_utime(CyS path, void* list, bool follow)` | sets the times: a list of seconds, nanoseconds, seconds, nanoseconds; an empty one: now |
| `CyS cys_finalpath(CyS path)` | Windows: the real name of an existing path, `""` when there is none |
| `bool cys_copyfile(CyS from, CyS to, bool link)` | copies a file with all that belongs to it; an existing target is overwritten; false: Windows refuses, a copy by reading may work |
| `CyListStr* cys_streams(CyS path)` | Windows: the names of the further streams of a file |
| `CyR cys_tempdir(void)` | directory for temporary files, without a trailing separator |
| `CyR cys_abspath(CyS path)` | absolute form with `.` and `..` resolved by text; the path need not exist |
| `i64 cys_run(CyListStr* argv, CyS stdin_text)` | runs a program to its end without a shell and returns a handle; stdin is `stdin_text`, or empty when None |
| `i64 cys_run_code(i64 h)` | exit code; on POSIX minus the signal number when a signal ended the program |
| `CyR cys_run_out(i64 h)` | everything it wrote to stdout, as text (`\r\n` becomes `\n`, invalid UTF-8 becomes U+FFFD) |
| `CyR cys_run_err(i64 h)` | the same for stderr |
| `void cys_run_free(i64 h)` | releases the result; harmless when repeated. Any other use of a released handle raises ValueError |
| `i64 cys_tcp_connect(CyS host, i64 port, f64 timeout)` | connects over IPv4 or IPv6, trying every address; `timeout` > 0 limits connecting (not the name lookup) and each later send and receive |
| `i64 cys_tcp_listen(CyS host, i64 port, i64 backlog)` | listening socket; host `""` accepts IPv4 and IPv6 on all interfaces, port 0 picks a free port, backlog < 1 means 128 |
| `i64 cys_tcp_accept(i64 listener)` | waits for a connection and returns its handle |
| `void cys_tcp_send(i64 h, CyListU8* data)` | sends everything |
| `CyListU8* cys_tcp_recv(i64 h, i64 max)` | waits for data and returns 1 to `max` bytes (at most 64 KB at a time), or an empty list when the peer has closed |
| `void cys_tcp_close(i64 h)` | closes; harmless when repeated. Calls of other threads that wait on the socket end with an error or, on POSIX, with the end of the stream |
| `bool cys_tcp_poll(i64 h, f64 seconds)` | waits until there is something to read, the end of the stream included; false when nothing came. Negative: waits for ever |
| `void cys_tcp_timeout(i64 h, f64 seconds)` | the limit for each later send and receive; 0 waits for ever |
| `void cys_tcp_shutdown(i64 h)` | nothing more will be sent: the peer reads the end of the stream, receiving goes on |
| `i64 cys_tcp_port(i64 h)` | local port, for a listener opened with port 0 |

Notes

* Handles are numbers with a generation, valid in all threads. A stale or invented one raises, it never touches foreign memory.
  They are not collected: the library should wrap them in a class with `close`/`__exit__`.
* `cys_run` looks a bare program name up in `PATH` only (Windows would also search the current directory) and adds `.exe`. A batch
  file needs its extension (`npm.cmd`), gets arguments with spaces, `,`, `;` or `=` in quotes (`%~1` removes them), and is refused with ValueError when an argument contains one of `" % ! ^ & | < > ( )`
  or a line break, because `cmd.exe` would interpret it.
* Sockets have `TCP_NODELAY` set.
| `CyR cys_sock_address(i64 h, bool peer)`, `CyR cys_resolve(CyS host, bool v6)` | `"127.0.0.1\t8000"` of this or the other side, address of a name |
| `i64 cys_udp_open(bool v6)`, `void cys_udp_bind(i64 h, CyS host, i64 port)`, `void cys_udp_send(i64 h, CyListU8* data, CyS host, i64 port)`, `CyListU8* cys_udp_recv(i64 h, i64 max)`, `CyR cys_udp_sender(void)` | UDP sockets; the last one names the sender of the packet that was received last |
| `void cys_sock_option(i64 h, i64 option, i64 value)` | 1 broadcast, 2 no delay, 3 keep alive |
| `i64 cys_spawn(CyListStr* argv, i64 in, i64 out, i64 err, CyS cwd, CyListStr* env)` | starts a program and goes on; 0 inherits a stream, 1 a pipe, 2 nowhere, 3 (err) where stdout goes. `_file`, `_wait`, `_talk`, `_got`, `_code`, `_pid`, `_kill`, `_free` take its handle |
| `CyListU8* cys_fiber_poll(void* sockets, CyListU8* writes, f64 seconds)` | for `_fibers.cyp`: which sockets are ready |
