#!/usr/bin/python3 -I
# Push the idle Rockstar Launcher / Social Club (emulated Chromium) pages to zram while GTA runs.
# A cgroup memory limit can't do it: pages stay charged to the cgroup that allocated them, and the
# launcher starts before we can move it. MADV_PAGEOUT via process_madvise works on any process.
# Pages come back on their own (from zram, fast) if the launcher is used again.
import ctypes, os, sys
NR_PIDFD_OPEN, NR_PROCESS_MADVISE, MADV_PAGEOUT = 434, 440, 21   # aarch64 = asm-generic numbers
libc = ctypes.CDLL(None, use_errno=True)
class iovec(ctypes.Structure):
    _fields_ = [("base", ctypes.c_void_p), ("len", ctypes.c_size_t)]
def targets():
    for p in os.listdir("/proc"):
        if not p.isdigit():
            continue
        try:
            cmd = open(f"/proc/{p}/cmdline", "rb").read()
        except OSError:
            continue
        if cmd.startswith(b"C:\\Program Files\\Rockstar Games\\"):   # launcher + Social Club only, never GTA5.exe
            yield int(p)
def before(pid):
    try:
        return sum(int(l.split()[1]) for l in open(f"/proc/{pid}/status") if l.startswith("VmRSS"))
    except OSError:
        return 0
total = 0
for pid in targets():
    rss0 = before(pid)
    fd = libc.syscall(NR_PIDFD_OPEN, pid, 0)
    if fd < 0:
        continue
    try:
        for line in open(f"/proc/{pid}/maps"):
            a, b = (int(x, 16) for x in line.split()[0].split("-"))
            v = iovec(a, b - a)
            libc.syscall(NR_PROCESS_MADVISE, fd, ctypes.byref(v), 1, MADV_PAGEOUT, 0)
    except OSError:
        pass
    finally:
        os.close(fd)
    total += rss0 - before(pid)
if "-v" in sys.argv:
    print(f"paged out {total // 1024} MB")
