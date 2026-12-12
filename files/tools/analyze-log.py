#!/usr/bin/env python3
"""Report for a gta-logger session. Usage: analyze-log.py [file.jsonl(.gz)]  (default: newest)"""
import collections, glob, gzip, json, os, statistics as st, sys

files = sys.argv[1:] or sorted(glob.glob(os.path.expanduser('~/gta-test/logs/gta-*.jsonl*')))[-1:]
for path in files:
    op = gzip.open if path.endswith('.gz') else open
    L = [json.loads(l) for l in op(path, 'rt')]
    S = [x for x in L if x['type'] == 's']
    end = next((x for x in L if x['type'] == 'end'), None)
    print(f'=== {os.path.basename(path)}: {len(S)} samples, {S[-1]["t"] / 60:.1f} min' if S else path)
    if not S:
        continue
    print('end:', 'still running / logger stopped' if not end else (end['coredumps'] or 'clean exit, no coredump'))
    avg = lambda v: sum(v) / len(v)
    # temperatures
    zmax = collections.defaultdict(float)
    hot = 0
    for s in S:
        for z, v in s['temp'].items():
            zmax[z] = max(zmax[z], v)
        hot += max(s['temp'].values()) >= 70
    print('hottest zones:', ', '.join(f'{z} {v}' for z, v in sorted(zmax.items(), key=lambda x: -x[1])[:6]))
    print(f'time >= 70 C: {100 * hot / len(S):.0f}%   avg max-zone {avg([max(s["temp"].values()) for s in S]):.1f} C')
    # cpu freq vs caps
    for p in S[0]['freq']:
        cur = [s['freq'][p][0] for s in S]; cap = [s['freq'][p][1] for s in S]
        atcap = sum(1 for s in S if s['freq'][p][0] >= s['freq'][p][1] - 1)
        print(f'{p}: cur avg {avg(cur):.0f} MHz, cap avg {avg(cap):.0f} (min {min(cap)}), at cap {100 * atcap / len(S):.0f}%')
    print('core load avg:', [round(avg([s['core'][c] for s in S])) for c in range(len(S[0]['core']))])
    g = [s['gpu'] for s in S]
    busy = [x['busy'] for x in g if x['busy'] is not None]
    res = collections.Counter()
    for x in g:
        res.update(x['res'])
    tot = sum(res.values()) or 1
    print(f'GPU: busy avg {avg(busy):.0f}% p90 {sorted(busy)[int(len(busy) * .9)]:.0f}%' if busy else 'GPU busy: n/a',
          '| residency', {k: f'{100 * v / tot:.0f}%' for k, v in sorted(res.items(), key=lambda x: int(x[0]))})
    # GTA threads: cpu and wait by thread name
    th = collections.defaultdict(lambda: [0, 0, 0, collections.Counter(), None])
    for s in S:
        for tid, name, cpu, wait, nice, last in s['gta']['threads']:
            e = th[(tid, name)]; e[0] += cpu; e[1] += wait; e[2] += 1; e[3][last] += 1; e[4] = nice
    n = len(S)
    print(f'GTA: cpu avg {avg([s["gta"]["cpu"] for s in S]):.0f}%  wait-for-core avg {avg([s["gta"]["wait"] for s in S]):.0f}%  '
          f'rss max {max(s["gta"]["rss"] for s in S)} MB  swap max {max(s["gta"]["swap"] for s in S)} MB  '
          f'disk read avg {avg([s["gta"]["read_mb"] for s in S]):.1f} MB/s')
    print('  top threads (cpu% / wait% averaged over the session, nice, cores used):')
    for (tid, name), e in sorted(th.items(), key=lambda x: -(x[1][0] + x[1][1]))[:14]:
        cores = ','.join(str(c) for c, _ in e[3].most_common(3))
        print(f'   {tid:>7} {name[:22]:22} cpu {e[0] / n:5.1f}  wait {e[1] / n:5.1f}  nice {e[4]:>3}  cores {cores}')
    # memory
    m = [s['mem'] for s in S]
    print(f'memory: avail min {min(x["avail"] for x in m)} MB avg {avg([x["avail"] for x in m]):.0f}; swap used max '
          f'{max(x["swap_used"] for x in m)} MB; zram {m[-1]["zram_orig"]}->{m[-1]["zram_mem"]} MB; '
          f'PSI mem some avg {avg([x["psi"]["memory_some"] for x in m]):.1f} full {avg([x["psi"]["memory_full"] for x in m]):.1f}, '
          f'io some {avg([x["psi"]["io_some"] for x in m]):.1f}, cpu some {avg([x["psi"]["cpu_some"] for x in m]):.1f}')
    vm = collections.Counter()
    for s in S:
        vm.update(s['vm'])
    dur = S[-1]['t'] - S[0]['t'] or 1
    print('  per second:', {k: round(v / dur) for k, v in vm.items()})
    # launcher cgroup
    lc = [s['lcg'] for s in S]
    print(f'launcher cgroup: cpu avg {avg([x["cpu"] for x in lc]):.0f}%, throttled {sum(x["throttled_ms"] for x in lc) / 1000:.0f} s total, '
          f'mem max {max(x["mem"] for x in lc)} MB, swap max {max(x["swap"] for x in lc)} MB, memory.high hits {sum(x["high_events"] for x in lc)}')
    # background processes
    bg = collections.defaultdict(lambda: [0, 0, 0, 0, None, None, None])
    for s in S:
        for pid, name, cpu, wait, nice, aff, rss, swp, cg in s['bg']:
            e = bg[(pid, name)]; e[0] += cpu; e[1] += wait; e[2] = max(e[2], rss); e[3] = max(e[3], swp); e[4] = nice; e[5] = aff; e[6] = cg
    print('background (avg cpu% / wait%, max RSS / swap MB, nice, cores):')
    for (pid, name), e in sorted(bg.items(), key=lambda x: -x[1][0])[:16]:
        print(f'   {pid:>7} {str(name)[:20]:20} cpu {e[0] / n:5.1f} wait {e[1] / n:4.1f}  rss {e[2]:5} swap {e[3]:5}  nice {e[4]} cores {e[5]}')
    gc = [s['gcg'] for s in S if 'gcg' in s]
    if gc:
        print(f"GTA memory cgroup: max {max(x['mem'] for x in gc)} MB, swap max {max(x['swap'] for x in gc)} MB, memory.low reached {gc[-1]['low_events']} times")
    pw = [s['pwr']['w'] for s in S]
    print(f'battery: {S[0]["pwr"]["status"]} -> {S[-1]["pwr"]["status"]}, {S[0]["pwr"]["cap"]}% -> {S[-1]["pwr"]["cap"]}%, power avg {avg(pw):.2f} W')
