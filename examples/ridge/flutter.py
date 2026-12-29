"""Silk flight. Continuous, two-ended friction, flutter and mountain air."""
from pathlib import Path
import json
import sys
import numpy as np
import soundfile as sf
from scipy import signal

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "src/sculpt"))
sys.path.insert(0, str(ROOT / ".cartograph/departments/sound-design"))
from foley import Stage
from validate import audit_sfx
import dsp


def boot(event, index):
    """A leather heel, a delayed toe and a soft scatter of grit on the paving."""
    rng = np.random.default_rng(518 + event["tick"])
    pitch = rng.uniform(0.78, 0.95)
    t = np.arange(12000)/48000
    foot = dsp.band_noise(0.25, 66, 181, rng)*np.exp(-t*27)
    foot += 0.58*dsp.band_noise(0.25, 237, 637, rng)*np.exp(-t*33)
    heel = dsp.foley_sample("conga-mut-rr1.wav", pitch=0.54*pitch, dur_s=0.12,
                            hp_hz=96, lp_hz=1702).mean(axis=0)
    foot[:len(heel)] += 0.48*heel
    grit = dsp.foley_sample("shaker-lo-a.wav", pitch=0.42*pitch, dur_s=0.15,
                            hp_hz=1300, lp_hz=6400).mean(axis=0)
    delay = int(rng.uniform(0.033, 0.058)*48000)
    foot[delay:delay+len(grit)] += 0.127*grit
    foot[delay:delay+len(heel)] += 0.28*heel
    return 0.86*event["impulse"]*foot*(1-np.exp(-t*1280))


def read_cues(folder):
    cues = json.loads((folder/"events.json").read_text())
    if "cinch" in cues["controls"]:
        throat, rate = sf.read(folder/"sigh.wav")
        if rate != cues["rate"] or throat.shape != (cues["samples"],):
            raise ValueError("Expected a mono throat stem on the performance clock")
        cues["sigh"] = throat
    return cues


def mix(cues, *, pre_master=False, light_silk=False):
    continuous = {"rail", "slide0"} <= cues["controls"].keys()
    # Distance bed for the long descent, leaving room for the two impacts.
    pressure, flutter, grain, snap = ((0.046, 0.037, 0.053, 0.263) if continuous else
                                     (0.116, 0.052, 0.114, 0.55))
    portrait = "cuff" in cues["controls"]
    if portrait:
        pressure, flutter, grain, snap = 0.041, 0.032, 0.052, 0.226
    if pre_master:
        # Keep fast hem acceleration audible without masking the quieter intake.
        pressure, flutter, grain, snap = 0.021, 0.017, 0.024, 0.088
    if light_silk:
        pressure, flutter, grain, snap = 0.004, 0.007, 0.013, 0.041
        # A light fabric radiates the short changes in strain more clearly
        # than sustained tension. Smooth the 300 Hz solver keys over 20 ms
        # and measure each rise above the preceding 100 ms average.
        controls = cues["controls"].copy()
        for name in ("pull", "snap0", "snap1", "folds"):
            if name not in controls:
                continue
            keys = np.array(controls[name], dtype=float)
            if not np.all(np.diff(keys[:, 0]) == 160):
                raise ValueError("Light silk needs 300 Hz motion keys")
            fast, slow = keys[0, 1], keys[0, 1]
            for key in keys:
                fast += (key[1]-fast)/6
                slow += (fast-slow)/30
                key[1] = 0.63*fast+1.35*max(fast-slow, 0)
            controls[name] = keys.tolist()
        cues = dict(cues, controls=controls)
    if "sigh" in cues:
        pressure, flutter, grain, snap = (0.68*x for x in (pressure, flutter, grain, snap))
    stage = Stage(cues)
    rng = np.random.default_rng(582104)
    length = cues["samples"]/cues["rate"]

    def breeze(lo, hi):
        return dsp.band_noise(length, lo, hi, rng)

    def fibers(low, high, pitch):
        return dsp.foley_grain_cloud(["shaker-lo-b.wav", "cabasa-a.wav", "shaker-lo-a.wav"],
                                     length, 176, pitch, (0.014, 0.069), rng, low, high)

    # The common low band keeps the valley bed stable as the camera turns.
    air = 0.57*breeze(71, 206)+0.31*breeze(278, 612)
    flank = np.stack([air+0.47*breeze(143, 337)+0.13*breeze(630, 1970) for _ in range(2)])
    if continuous and not pre_master:
        # Broad air across the ledge. It stays in the landscape as the listener
        # changes direction, separate from sound radiated by the moving hems.
        swell = 0.55+0.45*signal.windows.tukey(round(length*48000), alpha=0.62)
        bed = (0.54*breeze(136, 278)+0.54*breeze(327, 824)+0.28*breeze(952, 2190))*swell
        stage.mix.place(bed, 0, (0.011, 0.006))
        stage.mix.place(bed[:-281], 281, (0.004, 0.012))
    if light_silk:
        flank = 0.29*flank+0.14*signal.sosfilt(
            signal.butter(2, 455, btype="highpass", fs=48000, output="sos"), flank)
    stage.texture("gust", flank*(0.64 if portrait else 1), lambda v: 0.046+0.021*v)
    drum = breeze(119, 287)+0.43*breeze(337, 864)
    stage.texture("pull", drum, lambda v: pressure*(v/0.085)**2.6, travel=True)

    for i in ("0", "1"):
        # Broad rushing sound as air strikes the panel, then the higher
        # frequency sound of loose ends flipping past one another.
        wake = 0.72*breeze(186, 425)+0.68*breeze(600, 1290)+0.25*breeze(1290, 3290)
        stage.texture("lift"+i, wake, lambda v: flutter*v**1.25, travel=True)
        trail = fibers(612, 8050, (0.32, 0.86))+0.38*breeze(1510, 4380)
        stage.texture("turn"+i, trail, lambda v: grain*v**0.89, travel=True)
        crisp = fibers(387, 4982, (0.22, 0.61))+0.62*breeze(331, 2489)
        # Damped body response excited by changes in end velocity.
        resonant = signal.lfilter(*signal.iirpeak(294+int(i)*74, 2.4, fs=48000), crisp, axis=-1)
        stage.texture("snap"+i, crisp+1.9*resonant, lambda a: snap*a/(a+44), travel=True)

    if "folds" in cues["controls"]:
        layers = fibers(1150, 9000, (0.55, 0.96))+0.30*breeze(2400, 7800)
        stage.texture("folds", layers, lambda v: 0.16*v**0.68, travel=True)
    if "rail" in cues["controls"]:
        slide = fibers(490, 3840, (0.28, 0.56))+0.38*breeze(217, 854)
        friction = 0.069 if pre_master else (0.168 if continuous or portrait else 0.263)
        stage.texture("rail", slide, lambda v: friction*v**0.84, travel=True)
        foot_gain = 0.42 if pre_master else (0.64 if continuous else 1)
        stage.impacts("step", lambda e, i: foot_gain*boot(e,i), [(4.9, 0.41, 0.18), (9.6, -0.7, 0.09)])
        # Short distant bird calls, fixed to the market ambience.
        for onset, span, pan in [(0.32, 0.105, -0.75), (0.57, 0.089, -0.72), (1.57, 0.138, 0.58)]:
            u = np.arange(round(span*48000))/(span*48000)
            sweep = 3160+420*pan-683*u+462*np.sin(5.3*u)+43*np.sin(33*u)
            phase = 2*np.pi*np.cumsum(sweep)/48000
            chirr = (np.sin(phase)+0.18*np.sin(2*phase))*np.sin(np.pi*u)**2
            stage.mix.place(chirr*(0.3 if pre_master else (0.55 if portrait else 1)), round(onset*48000), (0.0072*(1-pan), 0.0072*(1+pan)))

    if portrait:
        # Wrist travel brushes the wool facing. Different resonances for the
        # intake through parted lips and the softer outgoing air.
        wool = fibers(326, 4320, (0.19, 0.398))+0.49*breeze(386, 1720)
        cuff = 0.021 if light_silk else (0.048 if pre_master else 0.085)
        stage.texture("cuff", wool, lambda v: cuff*v**1.18, travel=True)
        air = breeze(489, 4360)*(1+0.18*breeze(15, 42))
        throat = breeze(210, 521)
        def cavity(hz, q):
            return signal.lfilter(*signal.iirpeak(hz, q, fs=cues["rate"]), air)
        intake = 0.14*air+0.56*throat+1.12*cavity(989, 3.1)+0.49*cavity(2370, 4.7)
        outgoing = 0.58*throat+1.3*cavity(713, 2.7)+0.41*cavity(1880, 3.4)
        inhale = 0.016 if light_silk else (0.027 if pre_master else 0.049)
        exhale = 0.023 if light_silk else (0.038 if pre_master else 0.061)
        if "sigh" in cues:
            # The dry stem already has its chest envelope. Position it at
            # the moving mouth without applying the same gain a second time.
            dry = np.pad(cues["sigh"], (0, cues["samples"]-len(cues["sigh"])))
            stage.texture("release", dry, lambda _: 0.43 if pre_master else 0.65, travel=True)
            inhale *= 1.36
            exhale *= 1.19
        stage.texture("intake", intake, lambda v: inhale*v**1.55, travel=True)
        stage.texture("release", outgoing, lambda v: exhale*v**1.35, travel=True)

    if "slide0" in cues["controls"]:
        from rustle import catch
        from sound import nasal_breath
        for i in ("0", "1"):
            scrape = fibers(781, 6250, (0.45, 0.82))+0.36*breeze(813,3819)
            stage.texture("slide"+i, scrape, lambda v: (0.028 if pre_master else (0.082 if continuous else 0.12))*v**0.73, travel=True)
        strike_gain = 0.221 if pre_master else (0.61 if continuous else 1)
        stage.impacts("catch", lambda e, i: strike_gain*catch(e,i), [(6.4, -0.28, 0.14), (24.9, 0.48, 0.062)])
        nasal_breath(stage, breeze, cues["rate"], level=0.079 if pre_master else (0.188 if continuous else 0.36))
    if "ear" in cues["controls"]:
        # Separate movement of the short hairs from the cloth sliding on keratin.
        flick = fibers(367, 5430, (0.39, 0.88))+0.41*breeze(441, 2246)
        stage.texture("ear", flick, lambda v: (0.029 if pre_master else 0.066)*v, travel=True)
    if "wool" in cues["controls"]:
        # Quiet brushing of fibres, with a soft body from the basket.
        # Draw this last to preserve the other listeners' matching sources.
        comb = fibers(1340, 7380, (0.34, 0.69))+0.19*breeze(1120, 4860)
        basket = signal.lfilter(*signal.iirpeak(428, 1.7, fs=48000), breeze(212, 1170))
        stage.texture("wool", comb+0.53*basket, lambda v: 0.058*v**0.81, travel=True)
    if "petals" in cues["controls"]:
        # Paper-dry heads chatter at the top of the moving bunch. The
        # hollow jar adds a low, damped return to rubbing at the tie.
        crush = fibers(1730, 10300, (0.68, 1.19))
        leaf = 0.31*breeze(870, 6030)*(1+0.35*breeze(27, 56))
        pot = signal.lfilter(*signal.iirpeak(476, 4.3, fs=48000), breeze(225, 1109))
        stage.texture("petals", crush+leaf+0.41*pot, lambda v: 0.158*v**0.77, travel=True)
    if "cinch" in cues["controls"]:
        # Wool pulling against itself, with a short hollow resonance from
        # the sleeve. Draw last so the common gust survives a change of shot.
        nap = fibers(640, 5280, (0.27, 0.59))+0.54*breeze(425, 1560)
        tube = signal.lfilter(*signal.iirpeak(362, 2.1, fs=48000), breeze(170, 761))
        level = 0.009 if pre_master else 0.017
        stage.texture("cinch", nap+0.85*tube, lambda v: level*v**0.91, travel=True)
    if pre_master:
        return stage.mix.audio, stage.arrivals
    pcm = dsp.master_sfx(stage.mix.audio, target_lufs=-22, comp_threshold_db=-17,
                         comp_ratio=1.7, max_peak_db=-2.3)
    return dsp.apply_edge_fades(pcm, 102, 182),stage.arrivals


if __name__ == "__main__":
    folder = Path(sys.argv[1])
    audio,arrivals = mix(read_cues(folder))
    wav = dsp.save_wav(folder/"silk.wav", audio)
    check = audit_sfx(wav)
    report = {"audio": {**check.to_dict(), "path": wav.name}, "arrivals": arrivals}
    (folder/"mix.json").write_text(json.dumps(report, indent=2)+"\n")
    print(report)
    if not check.passed:
        raise SystemExit(1)
