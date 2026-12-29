"""Resume exact 1152 x 480 P6 frames from the current performance."""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import os
import subprocess
import sys

work = Path(sys.argv[1])
play = work/'play'
stamp = max(play.stat().st_mtime_ns, (work/'timing.json').stat().st_mtime_ns)
workers = int(os.getenv('WORKERS', '22'))
jobs = min(workers, 2)


def pending(i):
    path = work/'film'/f'{i:04}.ppm'
    if not path.is_file():
        return True
    info = path.stat()
    return info.st_size != 1658896 or info.st_mtime_ns < stamp


def render(k):
    chunk = order[k::jobs]
    if chunk:
        with (work/f'render{k}.log').open('a') as log:
            subprocess.run([play,work,'1',str(workers//jobs),*map(str,chunk)],stdout=log,check=True)


picks = [0,37,95,173,270,351,392,424,532,577,643,676,717,799,854,929,967,1030,1153,
         1223,1382,1433,1451,1490,1558,1605,1626,1705,1771,1837,1901,1940,1982]
order = list(dict.fromkeys(i for i in picks+list(range(1983)) if pending(i)))
print('Pending', len(order), flush=True)
with ThreadPoolExecutor(jobs) as pool:
    list(pool.map(render, range(jobs)))
if any(pending(i) for i in range(1983)):
    raise ValueError('Incomplete picture')
