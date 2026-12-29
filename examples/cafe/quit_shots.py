"""Schedule whole shots so every process owns one uninterrupted camera history."""
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
from pathlib import Path
import subprocess
import sys


def render(work, workers, first=0, past=None, *, gpu=False):
    mode = 'gpu' if gpu else 'native'
    hero = gpu and os.environ.get('SCULPT_HERO') == '1'
    sensor = 'gpu-native' if gpu else 'native'
    if hero:
        sensor = 'gpu-cinematic-2x'
    cuts = json.loads((work/'cuts.json').read_text())
    if past is None:
        past = cuts[-1]
    if not 0 <= first < past <= cuts[-1] or not 1 <= workers <= 64:
        raise ValueError('Check frame range and worker count')
    shots = [(a,max(first,a),min(b,past)) for a,b in zip(cuts,cuts[1:]) if b>first and a<past]
    jobs = min(len(shots), workers, max(1,int(os.environ.get('SHOT_JOBS','2' if gpu else '3'))))
    film = work/'film'
    film.mkdir(exist_ok=True)
    manifest = film/'final.json'
    stamp = work/'channel'
    if stamp.exists() and stamp.read_text().strip() != 'development':
        raise ValueError('These shots need a development snapshot')
    if manifest.exists():
        prior = json.loads(manifest.read_bytes())
        if prior.get('sensor', 'native') != sensor:
            raise ValueError('Cannot mix render sensors in the same folder')
        if gpu and prior.get('samples') != int(os.environ.get('SCULPT_SPP','4')):
            raise ValueError('GPU sample count changed. Use a separate output folder')
        if (prior.get('channel') != ('development' if stamp.exists() else None)
                or bool(prior.get('nativeSensor')) != (not hero)):
            raise ValueError('Shot output belongs to a different render channel or sensor')
    elif stamp.exists() and any(film.glob('*.ppm')):
        raise ValueError('Unmarked frames in native shot output')

    def shoot(bounds):
        start,lo,hi = bounds
        roll = work/'rolls'/str(start)
        roll.mkdir(parents=True, exist_ok=True)
        for name in ['voices','timing.json']:
            if not (roll/name).exists():
                (roll/name).symlink_to(Path('../..')/name)
        print(f'Shot {start}   frames {lo}–{hi-1}', flush=True)
        with (roll/'log').open('a') as log:
            subprocess.run([work/'play',roll,mode,str(workers//jobs),str(lo),str(hi)],
                           stdout=log,check=True)
        return roll,lo,hi

    def publish(roll,lo,hi):
        # Only the scheduler publishes. Validate before replacing any frame.
        source = roll/'film'
        spec = (source/'final.json').read_bytes()
        if stamp.exists() and json.loads(spec).get('channel') != 'development':
            raise ValueError('Wrong render channel in shot roll')
        if json.loads(spec).get('sensor', 'native') != sensor:
            raise ValueError('Unexpected sensor in shot roll')
        if manifest.exists():
            if manifest.read_bytes() != spec:
                raise ValueError('Inconsistent shot settings')
        else:
            temp = film/'final.json.tmp'
            temp.write_bytes(spec)
            temp.replace(manifest)
        for i in range(lo,hi):
            name = f'{i:04}.ppm'
            dest = film/name
            if dest.exists() and dest.samefile(source/name):
                continue
            # Publish completed frames without duplicating any pixel data.
            tmp = roll/(name+'.tmp')
            tmp.unlink(missing_ok=True)
            tmp.hardlink_to(source/name)
            tmp.replace(dest)

    with ThreadPoolExecutor(jobs) as pool:
        for job in as_completed([pool.submit(shoot,shot) for shot in shots]):
            publish(*job.result())


if __name__ == '__main__':
    gpu = sys.argv[1] == '--gpu'
    args = sys.argv[2:] if gpu else sys.argv[1:]
    render(Path(args[0]).resolve(), *map(int,args[1:]), gpu=gpu)
