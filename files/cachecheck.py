#!/usr/bin/python3 -I
# Delete GTA V's Mesa/Turnip shader cache if it is corrupt (run by gta-boost at boot, never while
# GTA runs). After a sudden power-off / freeze the index (foz_cache_idx.foz) can survive while the
# data file (foz_cache.foz) is truncated: Turnip then reads past its end when GTA creates its
# Vulkan device and GTA dies with "vkCreateDevice Exception 0xc0000005" (exit 0x3) at random
# launches. Measured 2026-12-12: 32661 index entries, 31009 records in the data file.
# Healthy caches are left alone; a deleted one is rebuilt by the driver (some extra stutter).
import glob, os, struct, sys

HDR = 16          # file header: b'\x81FOSSILIZEDB' + version + 3 reserved bytes
ENTRY = 40 + 16   # 40-char hash + payload header (size, format, crc, uncompressed size)


def records(path):
    """Count complete records; None if the file is damaged (bad magic or truncated)."""
    size = os.path.getsize(path)
    with open(path, 'rb') as f:
        if f.read(12) != b'\x81FOSSILIZEDB':
            return None
        off, n = HDR, 0
        while off < size:
            if off + ENTRY > size:
                return None
            f.seek(off + 40)
            psize = struct.unpack('<I', f.read(4))[0]
            if off + ENTRY + psize > size:
                return None
            off += ENTRY + psize
            n += 1
    return n


def check(data):
    idx = data[:-4] + '_idx.foz'
    if not os.path.exists(idx):
        return True
    nd, ni = records(data), records(idx)
    return nd is not None and ni is not None and ni <= nd


def main():
    roots = glob.glob('/var/home/*/.local/share/Steam/steamapps/shadercache/271590') + \
        glob.glob('/home/*/.local/share/Steam/steamapps/shadercache/271590') + \
        glob.glob('/run/media/*/*/steamapps/shadercache/271590') + \
        glob.glob('/run/media/*/steamapps/shadercache/271590')
    for root in roots:
        for data in glob.glob(f'{root}/mesa_shader_cache*/*/*/foz_cache.foz'):
            try:
                ok = check(data)
            except OSError:
                continue
            if not ok:
                for f in (data, data[:-4] + '_idx.foz'):
                    try:
                        os.remove(f)
                    except OSError:
                        pass
                print(f'cachecheck: removed corrupt shader cache {os.path.dirname(data)}', file=sys.stderr)


if __name__ == '__main__':
    main()
