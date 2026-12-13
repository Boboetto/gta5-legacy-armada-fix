#!/usr/bin/python3 -I
# gta-boost tuning overrides (benchmark sessions). Reads KEY=VALUE lines from the file given as
# argv[1] and prints only validated shell assignments, so a root script can source the result.
# Rules: stock clocks or lower only, curves must end at or below the default safe steps, and the
# 69.5 C safety step always stays. Anything invalid is silently ignored (defaults stay).
import sys

GPU_OK = {475, 550, 615, 680}                  # MHz, 680 = stock max
def freqs(policy):
    try:
        return {int(x) for x in open(f'/sys/devices/system/cpu/cpufreq/{policy}/scaling_available_frequencies').read().split()}
    except OSError:
        return set()
BIG_OK, PRIME_OK = freqs('policy3'), freqs('policy7')
BIG_FLOOR, PRIME_FLOOR = 1171200, 1977600      # freq above 69.5 C may not exceed these


# v5.3: temperature limit chosen by the user (70 default, at most 75 C). The last real step of a
# curve must sit at LIMIT-0.5 C and everything above it at or below the safe floor.
LIMIT = 70
try:
    for _l in open(sys.argv[1]):
        _k, _, _v = _l.strip().partition('=')
        if _k == 'TEMP_LIMIT' and 70 <= int(_v.strip().strip('"')) <= 75:
            LIMIT = int(_v.strip().strip('"'))
except (OSError, IndexError, ValueError):
    pass
SAFE = LIMIT * 1000 - 500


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
    if any(not 55000 <= t <= SAFE for t in temps[:-1]) or steps[-1][1] > floor:
        return None
    if SAFE not in temps:                      # keep the safety step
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
        if k == 'TEMP_LIMIT' and 70 <= int(v) <= 75:
            out.append(f'GPU_HOT={SAFE}')
        elif k == 'GPU_MAX_MHZ' and int(v) in GPU_OK:
            out.append(f'GPU_MAX_MHZ={int(v)}')
        elif k == 'LOAD_GRACE' and 0 <= int(v) <= 600:
            out.append(f'LOAD_GRACE={int(v)}')
        elif k in ('NO_AUDIO', 'NO_PIN', 'NO_HELPERS', 'NO_PROTECT', 'NO_CPU7', 'NO_PRETAME') and v in ('0', '1'):
            out.append(f'{k}={v}')
        elif k == 'PAGEOUT_START' and 60 <= int(v) <= 900:
            out.append(f'PAGEOUT_START={int(v)}')
        # v5.3 memory keys (no clocks involved): free-memory reserve, kswapd watermark gap, swap
        # eagerness, GTA's RAM protection, GPU buffer eviction while GTA runs
        elif k == 'GTA_MINFREE' and 65536 <= int(v) <= 524288:
            out.append(f'GTA_MINFREE={int(v)}')
        elif k == 'GTA_WSF' and 10 <= int(v) <= 1000:
            out.append(f'GTA_WSF={int(v)}')
        elif k == 'GTA_SWAPPINESS' and 0 <= int(v) <= 200:
            out.append(f'GTA_SWAPPINESS={int(v)}')
        elif k == 'GAME_LOW_MB' and 6144 <= int(v) <= 10240:
            out.append(f'GAME_LOW={int(v)}M')
        elif k == 'EVICT_OFF' and v in ('0', '1'):
            out.append(f'EVICT_OFF={v}')
        # v5.4: frequency floors (never above the curves' safe floors), sensor choice, peak-hold time
        elif k == 'PRIME_MIN_KHZ' and int(v) in PRIME_OK and int(v) <= PRIME_FLOOR:
            out.append(f'PRIME_MIN_KHZ={int(v)}')
        elif k == 'BIG_MIN_KHZ' and int(v) in BIG_OK and int(v) <= BIG_FLOOR:
            out.append(f'BIG_MIN_KHZ={int(v)}')
        elif k == 'CTL_AVG' and v in ('0', '1'):
            out.append(f'CTL_AVG={v}')
        elif k == 'HOLD_S' and 0 <= int(v) <= 30:
            out.append(f'HOLD_S={int(v)}')
        elif k == 'BIG_MAX_KHZ' and int(v) in BIG_OK and int(v) <= 2803200:   # stock max
            out.append(f'BIG_MAX_KHZ={int(v)}')
        # v5.3: up to the prime core's stock maximum (2.96 GHz on 8 Gen 2: stock, not overclock)
        elif k == 'PRIME_MAX_KHZ' and int(v) in PRIME_OK and int(v) <= 2956800:
            out.append(f'PRIME_MAX_KHZ={int(v)}')
        elif k == 'BIG_CURVE' and (c := curve(v, BIG_OK, BIG_FLOOR)):
            out.append(f'BIG_CURVE="{c}"')
        elif k == 'PRIME_CURVE' and (c := curve(v, PRIME_OK, PRIME_FLOOR)):
            out.append(f'PRIME_CURVE="{c}"')
    except ValueError:
        pass
print('\n'.join(out))
