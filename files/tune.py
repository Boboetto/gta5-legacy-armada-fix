#!/usr/bin/python3 -I
# gta-boost tuning overrides (benchmark sessions). Reads KEY=VALUE lines from the file given as
# argv[1] and prints only validated shell assignments, so a root script can source the result.
# Rules: stock clocks or lower only, curves must end at or below the default safe steps, and the
# 69.5 C safety step always stays. Anything invalid is silently ignored (defaults stay).
import sys

GPU_OK = {475, 550, 615}                       # MHz, stock max is 680: never above 615 here
def freqs(policy):
    try:
        return {int(x) for x in open(f'/sys/devices/system/cpu/cpufreq/{policy}/scaling_available_frequencies').read().split()}
    except OSError:
        return set()
BIG_OK, PRIME_OK = freqs('policy3'), freqs('policy7')
BIG_FLOOR, PRIME_FLOOR = 1171200, 1977600      # freq above 69.5 C may not exceed these


def curve(text, ok, floor):
    steps = []
    for e in text.split():
        t, f = e.split(':')
        t, f = int(t), int(f)
        if f not in ok:
            return None
        steps.append((t, f))
    temps = [t for t, _ in steps]
    if not steps or temps != sorted(temps) or temps[-1] != 999999:
        return None
    if any(not 55000 <= t <= 69500 for t in temps[:-1]) or steps[-1][1] > floor:
        return None
    if 69500 not in temps:                     # keep the safety step
        return None
    return ' '.join(f'{t}:{f}' for t, f in steps)


out = []
try:
    lines = open(sys.argv[1]).read().splitlines()
except (OSError, IndexError):
    lines = []
for line in lines:
    k, _, v = line.strip().partition('=')
    v = v.strip().strip('"')
    try:
        if k == 'GPU_MAX_MHZ' and int(v) in GPU_OK:
            out.append(f'GPU_MAX_MHZ={int(v)}')
        elif k == 'LOAD_GRACE' and 0 <= int(v) <= 600:
            out.append(f'LOAD_GRACE={int(v)}')
        elif k in ('NO_AUDIO', 'NO_PIN', 'NO_HELPERS', 'NO_PROTECT', 'NO_CPU7', 'NO_PRETAME') and v in ('0', '1'):
            out.append(f'{k}={v}')
        elif k == 'PAGEOUT_START' and 60 <= int(v) <= 900:
            out.append(f'PAGEOUT_START={int(v)}')
        elif k == 'BIG_MAX_KHZ' and int(v) in BIG_OK and int(v) <= 1651200:
            out.append(f'BIG_MAX_KHZ={int(v)}')
        elif k == 'PRIME_MAX_KHZ' and int(v) in PRIME_OK and int(v) <= 2476800:
            out.append(f'PRIME_MAX_KHZ={int(v)}')
        elif k == 'BIG_CURVE' and (c := curve(v, BIG_OK, BIG_FLOOR)):
            out.append(f'BIG_CURVE="{c}"')
        elif k == 'PRIME_CURVE' and (c := curve(v, PRIME_OK, PRIME_FLOOR)):
            out.append(f'PRIME_CURVE="{c}"')
    except ValueError:
        pass
print('\n'.join(out))
