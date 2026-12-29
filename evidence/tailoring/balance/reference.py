"""Extract periodic components from the CMU 02_01 BVH conversion (NumPy, SciPy)."""
import hashlib
import io
from pathlib import Path
import sys

import numpy as np
from scipy.spatial.transform import Rotation


def read(path):
    raw = Path(path).read_bytes()
    if hashlib.sha256(raw).hexdigest() != 'cf56db43157acc3d200b3d4215523f54d354a8926bea67e1f6c8031bd335ba7e':
        raise ValueError('Expected 02_01.bvh from una-dinosauria/cmu-mocap')
    return decode(raw, 343)


def decode(raw, expected_frames):
    """Read a checked CMU conversion and project it along the walking path."""
    hierarchy, motion = raw.decode().split('MOTION')
    # The first frame is a setup pose. This conversion uses intrinsic ZYX.
    frames = np.loadtxt(io.StringIO(motion.split('Time:')[1].split('\n', 1)[1]))[1:]
    points, rotations = {}, {}
    stack = []
    column = 3
    for line in hierarchy.splitlines():
        words = line.split()
        if not words:
            continue
        if words[0] in ('ROOT', 'JOINT'):
            name = words[1]
        elif words[0] == 'End':
            name = stack[-1] + 'Tip'
        elif words[0] == '{':
            stack.append(name)
        elif words[0] == '}':
            stack.pop()
        elif words[0] == 'OFFSET':
            if len(stack) == 1:
                points[name] = frames[:, :3]
            else:
                parent = stack[-2]
                points[name] = points[parent] + rotations[parent].apply(np.array(words[1:], float))
        elif words[0] == 'CHANNELS':
            rotation = Rotation.from_euler('ZYX', frames[:, column:column+3], degrees=True)
            rotations[name] = rotation if len(stack) == 1 else rotations[stack[-2]] * rotation
            column += 3
    assert frames.shape == (expected_frames, column)
    hip = (points['LeftUpLeg'] + points['RightUpLeg']) / 2
    forward = (hip[-1] - hip[0]) * [1, 0, 1]
    forward /= np.linalg.norm(forward)
    basis = np.array([np.cross([0, 1, 0], forward), [0, 1, 0], forward]).T
    return {k: v @ basis * (807 / (7.59 + 7.29)) for k, v in points.items()}


def angles(axis):
    return (np.degrees(np.arctan2(axis[:, 1], axis[:, 0])),
            np.degrees(np.arctan2(-axis[:, 2], axis[:, 0])))


def main(path):
    points = read(path)
    hip = (points['LeftUpLeg'] + points['RightUpLeg']) / 2
    shoulder = (points['LeftArm'] + points['RightArm']) / 2
    bank, turn = angles(points['LeftUpLeg'] - points['RightUpLeg'])
    roll, yaw = angles(points['LeftArm'] - points['RightArm'])
    # Heel contact and period in capture samples, estimated for this take.
    first, period = 73, 131.5
    t = np.arange(len(hip))
    phase = (t - first) / period
    cycle = np.linspace(0, 1, 401)

    def fit(name, signal, odd):
        def waves(at):
            return np.column_stack([fun(2*np.pi*at*h) for h in range(1 if odd else 2, 7, 2)
                                    for fun in (np.cos, np.sin)])
        matrix = np.column_stack([np.ones(len(t)), t, waves(phase)])
        weights = np.linalg.lstsq(matrix, signal, rcond=None)[0]
        print(name, 'trend/sample, then cosine and sine pairs', weights[1:].round(2))
        return waves(cycle) @ weights[2:]

    # Compare the two complete right strides without imposing a harmonic
    # model on the swinging ankle. Keep the residuals of the real take.
    ankle = points['RightFoot'][:, 2] - hip[:, 2]
    passes = [np.interp(cycle+i, phase, ankle) for i in (0, 1)]
    signals = dict(phase=cycle, side_mm=fit('side', hip[:, 0], True),
                   lift_mm=fit('lift', hip[:, 1], False),
                   forward_mm=fit('forward', hip[:, 2], False),
                   bank_deg=fit('bank', bank, True), turn_deg=fit('turn', turn, True),
                   shoulder_deg=fit('shoulder', roll, True), yaw_deg=fit('yaw', yaw, True),
                   rib_x_mm=fit('rib x', (shoulder-hip)[:, 0], True),
                   rib_z_mm=fit('rib z', (shoulder-hip)[:, 2], False),
                   ankle_mm=np.mean(passes, axis=0), first_mm=passes[0], second_mm=passes[1])
    np.savetxt(Path(__file__).with_name('reference.csv'), np.column_stack(list(signals.values())),
               fmt='%.5f', header=','.join(signals), delimiter=',', comments='')


if __name__ == '__main__':
    main(sys.argv[1])
