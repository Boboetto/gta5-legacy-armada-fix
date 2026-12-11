#!/usr/bin/python3 -I
# Keep cpu7 (prime core) for GTA's main thread while GTA runs.
#   cpu7.py free     every process allowed on all 8 cores (desktop, Steam, gamescope, daemons...)
#                    is limited to cpu0-6, every thread. Kernel threads, GTA and Wine processes
#                    (placed by gta-boost itself) are left alone.
#   cpu7.py restore  processes limited to exactly cpu0-6 get all cores back (run when GTA exits).
# Measured 2026-12-12: GTA's main thread, alone on cpu7 by affinity, still waited ~10% of the
# time for its core because kwin, Xwayland, Steam, inputplumber... could run there.
import os, sys

ALL = set(range(os.cpu_count()))
NO7 = ALL - {7}
PF_KTHREAD = 0x00200000


def skip(pid):
    try:
        st = open(f'/proc/{pid}/stat').read()
        flags = int(st.rsplit(')', 1)[1].split()[6])
        if flags & PF_KTHREAD:
            return True
        cmd = open(f'/proc/{pid}/cmdline', 'rb').read()
    except (OSError, ValueError, IndexError):
        return True
    # Wine/Proton side (GTA, launcher, helpers, wineserver): gta-boost places these itself
    return cmd[1:3] == b':\\' or b'wineserver' in cmd.split(b'\0')[0]


def main(mode):
    src, dst = (ALL, NO7) if mode == 'free' else (NO7, ALL)
    n = 0
    for p in os.listdir('/proc'):
        if not p.isdigit() or skip(p):
            continue
        try:
            tids = os.listdir(f'/proc/{p}/task')
        except OSError:
            continue
        for t in tids:
            try:
                if os.sched_getaffinity(int(t)) == src:
                    os.sched_setaffinity(int(t), dst)
                    n += 1
            except OSError:
                pass
    return n


if __name__ == '__main__':
    main(sys.argv[1] if len(sys.argv) > 1 else 'free')
