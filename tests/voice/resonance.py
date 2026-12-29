"""Find poles from a measured impulse response without reading any tract areas."""
from pathlib import Path
import sys
import numpy as np
from scipy.signal import find_peaks
from fit import TARGETS
d=Path(sys.argv[1])
for key in ['cylinder','ah','ee','oo','ih','uh','short']:
    samples=np.loadtxt(d/f'{key}.txt')
    assert np.isfinite(samples).all() and np.max(np.abs(samples[-100:]))<1e-10
    response=abs(np.fft.rfft(samples,48000))
    peaks=find_peaks(response,prominence=response.max()*.001,distance=100)[0][:3]
    expected=np.array([500,1500,2500] if key=='cylinder' else np.array(TARGETS['ah'])*24/22 if key=='short' else TARGETS[key])
    error=max(abs(peaks/expected-1))
    print(key,'Hz',peaks,'target',expected,'largest error %.2f%%'%(100*error))
    assert error<.05
