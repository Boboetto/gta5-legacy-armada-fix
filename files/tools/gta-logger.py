#!/usr/bin/env python3
"""GTA V session logger (user service). Idle until GTA5.exe runs, then every INTERVAL s writes one
JSON line to ~/gta-test/logs/gta-<start>.jsonl with:
  temps (every thermal zone), CPU freq per cluster (cur/max), load per core, GPU freq + residency +
  busy %, memory/swap/zram/PSI, battery power, GTA per-thread CPU and *wait for a core* (schedstat
  run_delay) with nice/affinity/last core, top background processes (CPU, wait, RSS, swap, cgroup),
  the launcher cgroup's CPU throttling and memory events.
When GTA exits: records coredumps since start, writes a summary line and gzips the file."""
import gzip, json, os, shutil, subprocess, time

INTERVAL = 3.0
OUT = os.path.expanduser('~/gta-test/logs')
HZ = os.sysconf('SC_CLK_TCK')
NCPU = os.cpu_count()
LCG = '/sys/fs/cgroup/gta-launcher'
GPU = '/sys/class/devfreq/3d00000.gpu'


def rd(p, default=''):
    try:
        with open(p) as f:
            return f.read()
    except OSError:
        return default


def rint(p, default=0):
    try:
        return int(rd(p).split()[0])
    except (ValueError, IndexError):
        return default


def find_gta():
    for p in os.listdir('/proc'):
        if p.isdigit() and rd(f'/proc/{p}/comm').strip() == 'GTA5.exe':
            return p
    return None


ZONES = []
for z in sorted(os.listdir('/sys/class/thermal')):
    if z.startswith('thermal_zone'):
        ZONES.append((rd(f'/sys/class/thermal/{z}/type').strip(), f'/sys/class/thermal/{z}/temp'))
POLICIES = sorted(d for d in os.listdir('/sys/devices/system/cpu/cpufreq') if d.startswith('policy'))


def temps():
    return {n: round(rint(p) / 1000, 1) for n, p in ZONES}


def cpustat():
    r = {}
    for l in rd('/proc/stat').splitlines():
        if l.startswith('cpu') and l[3].isdigit():
            f = list(map(int, l.split()[1:]))
            r[int(l.split()[0][3:])] = (sum(f), f[3] + f[4])
    return r


def gpu_trans():
    # trans_stat rows: "  from_freq: to... time(ms)"; keep freq -> total ms
    r = {}
    for l in rd(f'{GPU}/trans_stat').splitlines():
        s = l.replace('*', ' ').split()
        if s and s[0].endswith(':') and s[0][:-1].isdigit():
            r[int(s[0][:-1]) // 1000000] = int(s[-1])
    return r


def gpu_busy_ns(pid):
    tot = 0
    try:
        for fd in os.listdir(f'/proc/{pid}/fdinfo'):
            for l in rd(f'/proc/{pid}/fdinfo/{fd}').splitlines():
                if l.startswith('drm-engine-gpu:'):
                    tot += int(l.split()[1])
    except OSError:
        pass
    return tot


def vmstat():
    want = ('pswpin', 'pswpout', 'pgmajfault', 'workingset_refault_anon', 'workingset_refault_file')
    r = {}
    for l in rd('/proc/vmstat').splitlines():
        k, _, v = l.partition(' ')
        if k in want:
            r[k] = int(v)
    return r


def meminfo():
    m = {}
    for l in rd('/proc/meminfo').splitlines():
        k, _, v = l.partition(':')
        m[k] = int(v.split()[0]) // 1024
    zs = rd('/sys/block/zram0/mm_stat').split()
    psi = {}
    for res in ('cpu', 'memory', 'io'):
        for l in rd(f'/proc/pressure/{res}').splitlines():
            s = l.split()
            psi[f'{res}_{s[0]}'] = float(s[1].split('=')[1])
    return {'avail': m.get('MemAvailable'), 'free': m.get('MemFree'), 'shmem': m.get('Shmem'),
            'swap_used': m.get('SwapTotal', 0) - m.get('SwapFree', 0),
            'zram_orig': int(zs[0]) >> 20 if zs else None, 'zram_compr': int(zs[1]) >> 20 if zs else None,
            'zram_mem': int(zs[2]) >> 20 if zs else None, 'psi': psi}


def power():
    b = '/sys/class/power_supply/battery'
    i, v = rint(f'{b}/current_now'), rint(f'{b}/voltage_now')
    return {'status': rd(f'{b}/status').strip(), 'cap': rint(f'{b}/capacity'),
            'w': round(i * v / 1e12, 2), 'temp': rint(f'{b}/temp') / 10}


def task_stat(path):
    s = rd(f'{path}/stat')
    if not s:
        return None
    name = s[s.index('(') + 1:s.rindex(')')]
    r = s.rsplit(')', 1)[1].split()
    ss = rd(f'{path}/schedstat').split()
    return {'name': name, 'cpu': int(r[11]) + int(r[12]), 'nice': int(r[16]), 'last': int(r[36]),
            'run': int(ss[0]) if ss else 0, 'wait': int(ss[1]) if ss else 0}


def affinity(path):
    for l in rd(f'{path}/status').splitlines():
        if l.startswith('Cpus_allowed_list'):
            return l.split()[1]
    return '?'


def proc_mem(pid):
    m = {}
    for l in rd(f'/proc/{pid}/status').splitlines():
        if l.startswith(('VmRSS', 'VmSwap')):
            k, v = l.split(':')
            m[k] = int(v.split()[0]) // 1024
    return m.get('VmRSS', 0), m.get('VmSwap', 0)


GPID = [None]


def all_tasks():
    # per-thread detail only for GTA; every other process as one entry (process-level CPU time,
    # main-thread wait): ~10x fewer files to read per sample
    d = {}
    for p in os.listdir('/proc'):
        if not p.isdigit():
            continue
        if p == GPID[0]:
            try:
                tids = os.listdir(f'/proc/{p}/task')
            except OSError:
                continue
            for t in tids:
                st = task_stat(f'/proc/{p}/task/{t}')
                if st:
                    d[(p, t)] = st
        else:
            st = task_stat(f'/proc/{p}')
            if st:
                d[(p, p)] = st
    return d


def cg_launcher():
    c = {}
    for l in rd(f'{LCG}/cpu.stat').splitlines():
        k, _, v = l.partition(' ')
        c[k] = int(v)
    e = {}
    for l in rd(f'{LCG}/memory.events').splitlines():
        k, _, v = l.partition(' ')
        e[k] = int(v)
    return c, e, rint(f'{LCG}/memory.current') >> 20, rint(f'{LCG}/memory.swap.current') >> 20, \
        rd(f'{LCG}/cpu.max').strip()


def io_bytes(pid):
    r = {}
    for l in rd(f'/proc/{pid}/io').splitlines():
        k, _, v = l.partition(':')
        r[k] = int(v)
    return r.get('read_bytes', 0), r.get('write_bytes', 0)


def session(gpid):
    os.makedirs(OUT, exist_ok=True)
    GPID[0] = gpid
    start = time.time()
    path = os.path.join(OUT, time.strftime('gta-%Y%m%d-%H%M%S.jsonl'))
    f = open(path, 'w', buffering=1)
    f.write(json.dumps({'type': 'start', 't': start, 'pid': gpid}) + '\n')
    prev = None
    peak = {'temp': 0, 'avail_min': 1 << 30}
    n = 0
    while os.path.exists(f'/proc/{gpid}'):
        t0 = time.time()
        cur = {'t': t0, 'cs': cpustat(), 'tasks': all_tasks(), 'gt': gpu_trans(), 'gb': 0,  # GPU fdinfo reads removed 2026-12-12 (they go through the GPU driver; suspect in GPU faults)
               'vm': vmstat(), 'cg': cg_launcher(), 'io': io_bytes(gpid)}
        if prev:
            dt = cur['t'] - prev['t']
            rec = {'type': 's', 't': round(t0 - start, 1)}
            rec['temp'] = temps()
            rec['freq'] = {p: [rint(f'/sys/devices/system/cpu/cpufreq/{p}/scaling_cur_freq') // 1000,
                               rint(f'/sys/devices/system/cpu/cpufreq/{p}/scaling_max_freq') // 1000]
                           for p in POLICIES}
            rec['core'] = [round(100 * (1 - (cur['cs'][c][1] - prev['cs'][c][1]) /
                                        max(1, cur['cs'][c][0] - prev['cs'][c][0])))
                           for c in range(NCPU)]
            gt = {k: v - prev['gt'].get(k, 0) for k, v in cur['gt'].items()}
            tot = sum(gt.values()) or 1
            rec['gpu'] = {'mhz': rint(f'{GPU}/cur_freq') // 1000000, 'max': rint(f'{GPU}/max_freq') // 1000000,
                          'res': {k: round(100 * v / tot) for k, v in gt.items() if v},
                          'busy': round((cur['gb'] - prev['gb']) / (dt * 1e7), 1) if prev['gb'] else None}
            rec['mem'] = meminfo()
            rec['vm'] = {k: v - prev['vm'].get(k, 0) for k, v in cur['vm'].items()}
            rec['pwr'] = power()
            # per-thread deltas
            procs = {}
            gthreads = []
            for k, v in cur['tasks'].items():
                pv = prev['tasks'].get(k)
                if not pv:
                    continue
                cpu = 100 * (v['cpu'] - pv['cpu']) / HZ / dt
                wait = 100 * (v['wait'] - pv['wait']) / 1e9 / dt
                if k[0] == gpid:
                    if cpu >= 2 or wait >= 2:
                        gthreads.append([int(k[1]), v['name'], round(cpu), round(wait), v['nice'], v['last']])
                else:
                    e = procs.setdefault(k[0], [0.0, 0.0, None, None])
                    e[0] += cpu; e[1] += wait
                    if k[0] == k[1]:
                        e[2] = v['name']; e[3] = v['nice']
            gthreads.sort(key=lambda x: -(x[2] + x[3]))
            gtot = sum(x[2] for x in gthreads)
            gwait = sum(x[3] for x in gthreads)
            rss, swp = proc_mem(gpid)
            rd_b, wr_b = cur['io']
            rec['gta'] = {'cpu': round(gtot), 'wait': round(gwait), 'rss': rss, 'swap': swp,
                          'read_mb': round((rd_b - prev['io'][0]) / 1048576 / dt, 1),
                          'threads': gthreads[:30]}
            if n % 10 == 0:  # gamescope settings (Game Mode only: Steam's Xwayland is :0)
                try:
                    out = subprocess.run(['xprop', '-display', ':0', '-root'], capture_output=True,
                                         text=True, timeout=2).stdout
                    rec['gs'] = {l.split('(')[0].strip(): l.split('=', 1)[1].strip()[:60]
                                 for l in out.splitlines()
                                 if l.startswith('GAMESCOPE') and '=' in l and 'CURSOR' not in l}
                except Exception:
                    pass
            if n % 15 == 0:  # affinity of the top GTA threads every 30 s
                rec['gta']['aff'] = {x[0]: affinity(f'/proc/{gpid}/task/{x[0]}') for x in gthreads[:8]}
            top = sorted(procs.items(), key=lambda x: -(x[1][0] + x[1][1]))[:20]
            rec['bg'] = []
            for p, e in top:
                if e[0] < 1 and e[1] < 1:
                    continue
                r_, s_ = proc_mem(p)
                cgp = rd(f'/proc/{p}/cgroup').strip().rsplit('/', 1)[-1][:40]
                rec['bg'].append([int(p), e[2], round(e[0]), round(e[1]), e[3], affinity(f'/proc/{p}'), r_, s_, cgp])
            (c1, e1, mc, ms, cmax), (c0, e0, _, _, _) = cur['cg'], prev['cg']
            rec['lcg'] = {'cpu': round((c1.get('usage_usec', 0) - c0.get('usage_usec', 0)) / 1e4 / dt),
                          'throttled_ms': round((c1.get('throttled_usec', 0) - c0.get('throttled_usec', 0)) / 1000),
                          'nr_throttled': c1.get('nr_throttled', 0) - c0.get('nr_throttled', 0),
                          'mem': mc, 'swap': ms, 'cpu_max': cmax,
                          'high_events': e1.get('high', 0) - e0.get('high', 0)}
            ev = dict(l.split() for l in rd('/sys/fs/cgroup/gta-game/memory.events').splitlines() if l)
            rec['gcg'] = {'mem': rint('/sys/fs/cgroup/gta-game/memory.current') >> 20,
                          'swap': rint('/sys/fs/cgroup/gta-game/memory.swap.current') >> 20,
                          'low_events': int(ev.get('low', 0))}
            f.write(json.dumps(rec, separators=(',', ':')) + '\n')
            peak['temp'] = max(peak['temp'], max(rec['temp'].values()))
            peak['avail_min'] = min(peak['avail_min'], rec['mem']['avail'] or 0)
            n += 1
        prev = cur
        time.sleep(max(0.2, INTERVAL - (time.time() - t0)))
    time.sleep(5)
    since = time.strftime('%Y-%m-%d %H:%M:%S', time.localtime(start))
    cd = subprocess.run(['coredumpctl', 'list', '--no-pager', '--no-legend', '--since', since],
                        capture_output=True, text=True).stdout.strip()
    f.write(json.dumps({'type': 'end', 't': round(time.time() - start, 1), 'samples': n,
                        'coredumps': cd.splitlines(), **peak}) + '\n')
    f.close()
    with open(path, 'rb') as a, gzip.open(path + '.gz', 'wb') as b:
        shutil.copyfileobj(a, b)
    os.remove(path)
    # Proton overwrites steam-271590.log on every launch: keep this session's copy
    plog = os.path.join(OUT, 'steam-271590.log')
    try:
        if os.path.getmtime(plog) >= start:
            with open(plog, 'rb') as a, gzip.open(path.replace('.jsonl', '.proton.log.gz'), 'wb') as b:
                shutil.copyfileobj(a, b)
    except OSError:
        pass


def main():
    while True:
        g = find_gta()
        if g:
            try:
                session(g)
            except Exception as e:  # never die: log and keep watching
                os.makedirs(OUT, exist_ok=True)
                with open(os.path.join(OUT, 'logger-errors.txt'), 'a') as f:
                    f.write(f'{time.ctime()} {e!r}\n')
        time.sleep(5)


if __name__ == '__main__':
    main()
