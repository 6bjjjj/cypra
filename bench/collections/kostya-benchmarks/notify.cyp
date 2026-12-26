# How the collection measures: common/libnotify tells its runner where the measured part of a program begins and where it ends.
extern "libnotify.h" link "notify" def notify(msg: cstr)
extern "libnotify.h" link "notify" def notify_with_pid(msg: cstr)
