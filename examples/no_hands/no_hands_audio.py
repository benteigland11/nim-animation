#!/usr/bin/env python3
"""Procedural 48 kHz stereo audio synthesizer for 'No Hands' driven by cues.json.
100% synthesized in code (no external samples -> zero third-party audio credits needed)."""
import json, math, sys, wave, struct
import numpy as np

SR = 48000

def load_cues(path):
    with open(path) as f:
        return json.load(f)

def bandpass_noise(n, f_lo, f_hi, rng):
    x = rng.standard_normal(n).astype(np.float64)
    spec = np.fft.rfft(x)
    freqs = np.fft.rfftfreq(n, d=1.0 / SR)
    mask = (freqs >= f_lo) & (freqs <= f_hi)
    # Smooth skirt
    spec *= mask.astype(np.float64)
    y = np.fft.irfft(spec, n=n)
    mx = np.max(np.abs(y)) + 1e-9
    return y / mx

def add_event(L, R, t_sec, mono, gain=1.0, pan=0.0):
    i0 = int(round(t_sec * SR))
    if i0 >= len(L) or i0 + len(mono) <= 0:
        return
    a = max(0, i0)
    b = min(len(L), i0 + len(mono))
    sa = a - i0
    sb = sa + (b - a)
    gL = gain * math.cos((pan + 1.0) * math.pi * 0.25)
    gR = gain * math.sin((pan + 1.0) * math.pi * 0.25)
    L[a:b] += mono[sa:sb] * gL
    R[a:b] += mono[sa:sb] * gR

def synth_footstep(rng, impact=1.0):
    n = int(0.16 * SR)
    t = np.arange(n) / SR
    # Rubber sole thump (low damped body) + ribbed floor scuff
    thump = np.sin(2 * np.pi * (88.0 * np.exp(-t * 14.0)) * t) * np.exp(-t * 28.0)
    scuff = bandpass_noise(n, 700, 2600, rng) * np.exp(-t * 36.0) * 0.35
    sig = (thump * 0.85 + scuff) * (0.45 + 0.55 * min(1.5, impact))
    return sig

def synth_rail_clack(rng):
    n = int(0.24 * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    for dt_axle, amp in [(0.0, 1.0), (0.105, 0.78)]:
        i0 = int(dt_axle * SR)
        m = n - i0
        tt = np.arange(m) / SR
        hit = (np.sin(2 * np.pi * 115.0 * tt) * np.exp(-tt * 38.0) * 0.75 +
               bandpass_noise(m, 260, 1100, rng) * np.exp(-tt * 48.0) * 0.45)
        sig[i0:] += hit * amp
    return sig

def synth_jolt(rng, mag=1.5):
    n = int(0.45 * SR)
    t = np.arange(n) / SR
    body = np.sin(2 * np.pi * 54.0 * t) * np.exp(-t * 9.5) * 0.80
    rattle = bandpass_noise(n, 350, 1800, rng) * np.exp(-t * 12.0) * 0.25
    return (body + rattle) * min(1.4, mag / 1.5)

def synth_can_bounce(rng, speed=0.4):
    n = int(0.22 * SR)
    t = np.arange(n) / SR
    ring = (np.sin(2 * np.pi * 1680.0 * t) * np.exp(-t * 28.0) * 0.55 +
            np.sin(2 * np.pi * 2940.0 * t) * np.exp(-t * 36.0) * 0.35 +
            np.sin(2 * np.pi * 4310.0 * t) * np.exp(-t * 44.0) * 0.20)
    click = bandpass_noise(n, 1400, 5000, rng) * np.exp(-t * 70.0) * 0.30
    return (ring + click) * min(1.2, 0.4 + speed)

def synth_chime():
    n = int(1.35 * SR)
    t = np.arange(n) / SR
    sig = np.zeros(n)
    # Two-tone transit chime: E5 (659.25 Hz) -> C5 (523.25 Hz)
    for onset, freq in [(0.0, 659.25), (0.34, 523.25)]:
        i0 = int(onset * SR)
        m = n - i0
        tt = np.arange(m) / SR
        env = (1.0 - np.exp(-tt * 90.0)) * np.exp(-tt * 3.8)
        tone = (np.sin(2 * np.pi * freq * tt) * 0.78 +
                np.sin(2 * np.pi * freq * 2.0 * tt) * 0.16 * np.exp(-tt * 6.0) +
                np.sin(2 * np.pi * freq * 3.0 * tt) * 0.06 * np.exp(-tt * 9.0))
        sig[i0:] += tone * env
    return sig

def synth_door_hiss(rng, dur_sec=1.35):
    n = int(dur_sec * SR)
    t = np.arange(n) / SR
    env = np.sin(np.pi * np.clip(t / dur_sec, 0.0, 1.0)) ** 0.7
    hiss = bandpass_noise(n, 1200, 6500, rng) * env * 0.55
    slide = bandpass_noise(n, 180, 650, rng) * env * 0.35
    # End latch clack
    clack_i = int((dur_sec - 0.12) * SR)
    m = n - clack_i
    tt = np.arange(m) / SR
    clack = np.sin(2 * np.pi * 220.0 * tt) * np.exp(-tt * 42.0) * 0.65
    sig = hiss + slide
    sig[clack_i:] += clack
    return sig


def synth_pole_grab(rng):
    """Crisp two-hand palm slap + damped hollow steel stanchion ring when grabbing the pole."""
    dur = 0.28
    n = int(dur * SR)
    t = np.arange(n) / SR
    # Soft fleshy palm impact thud (140-480 Hz)
    slap = bandpass_noise(n, 220, 1400, rng) * np.exp(-t / 0.018) * 0.55
    # Hollow painted-steel pole resonant clink (430 Hz + 1140 Hz + 1960 Hz)
    ring = (np.sin(2 * np.pi * 430.0 * t) * np.exp(-t / 0.055) * 0.30 +
            np.sin(2 * np.pi * 1140.0 * t) * np.exp(-t / 0.032) * 0.16 +
            np.sin(2 * np.pi * 1960.0 * t) * np.exp(-t / 0.018) * 0.07)
    # Second hand gripping 75ms later
    n2 = int(0.075 * SR)
    out = slap + ring
    if n2 < n:
        t2 = np.arange(n - n2) / SR
        slap2 = bandpass_noise(n - n2, 260, 1500, rng) * np.exp(-t2 / 0.016) * 0.42
        ring2 = np.sin(2 * np.pi * 445.0 * t2) * np.exp(-t2 / 0.045) * 0.20
        out[n2:] += slap2 + ring2
    return out

def main():
    cues_path = sys.argv[1] if len(sys.argv) > 1 else "build/no_hands/cues.json"
    out_path  = sys.argv[2] if len(sys.argv) > 2 else "build/no_hands/nohands_audio.wav"
    cues = load_cues(cues_path)
    dur = float(cues["durationSec"])
    n = int(round(dur * SR))
    t = np.arange(n) / SR
    rng = np.random.default_rng(42)

    curve = cues["curve20Hz"]
    tc = np.array([c["tSec"] for c in curve])
    spd_c = np.interp(t, tc, [c["speedMps"] for c in curve])
    dist_c = np.interp(t, tc, [c["distM"] for c in curve])
    az_c = np.interp(t, tc, [c["az"] for c in curve])
    can_c = np.interp(t, tc, [c["canSpeed"] for c in curve])

    L = np.zeros(n, dtype=np.float64)
    R = np.zeros(n, dtype=np.float64)

    # 1. Continuous train bogie rumble + traction motor hum (scales smoothly to quiet idle at station stop!)
    max_spd = max(1.0, float(np.max(spd_c)))
    spd_norm = np.clip(spd_c / max_spd, 0.08, 1.10)
    rumble_L = bandpass_noise(n, 32, 145, rng) * spd_norm * 0.28
    rumble_R = bandpass_noise(n, 32, 145, rng) * spd_norm * 0.28
    mid_hum  = bandpass_noise(n, 145, 420, rng) * spd_norm * 0.08
    phase = 2 * np.pi * np.cumsum(165.0 + 75.0 * spd_norm) / SR
    motor = (np.sin(phase) * 0.014 + np.sin(2.0 * phase) * 0.006) * spd_norm
    air_L = bandpass_noise(n, 420, 3600, rng) * 0.038
    air_R = bandpass_noise(n, 420, 3600, rng) * 0.038
    L += rumble_L + mid_hum + motor + air_L
    R += rumble_R + mid_hum + motor + air_R

    # 2. Speed-coupled rail-joint clacks
    joint_step = 3.6 if max_spd < 6.0 else 12.0
    next_joint = joint_step * 0.65
    for k in range(0, n, 240):
        if dist_c[k] >= next_joint and spd_c[k] > 0.25:
            add_event(L, R, k / SR, synth_rail_clack(rng), gain=0.26 * (spd_c[k] / max_spd), pan=-0.12)
            next_joint += joint_step

    # 3. Suspension jolts & strap creaks on every AccelPulse
    for p in cues["pulses"]:
        mag = math.hypot(p["ax"], p["az"])
        pan = max(-0.4, min(0.4, -p["ax"] * 0.18))
        add_event(L, R, p["startSec"] + 0.02, synth_jolt(rng, mag), gain=0.38, pan=pan)

    # 4. Exact solver footstep contacts!
    for fc in cues["footContacts"]:
        pan = -0.22 if fc["foot"] == 0 else 0.22
        add_event(L, R, fc["tSec"], synth_footstep(rng, fc["impact"]), gain=0.44, pan=pan)

    # 5. Rolling aluminum can floor rattle + metallic bounces
    can_rattle = bandpass_noise(n, 550, 2200, rng) * np.clip(can_c * 1.4, 0.0, 1.0) * 0.11
    L += can_rattle * 0.9
    R += can_rattle * 1.1
    for b in cues["canBounces"]:
        add_event(L, R, b["tSec"], synth_can_bounce(rng, b["speed"]), gain=0.42, pan=0.18)

    # 6. Braking flange squeal & pneumatic brake release hiss
    brake_env = np.clip((-az_c - 0.55) / 1.2, 0.0, 1.0)
    squeal = (np.sin(2 * np.pi * 2480.0 * t + 1.5 * np.sin(2 * np.pi * 6.0 * t)) * 0.028 +
              np.sin(2 * np.pi * 3720.0 * t) * 0.015) * brake_env
    L += squeal * 0.85
    R += squeal * 1.15
    # Pole grab sound (palm slap + hollow metal stanchion ring)
    grab_sec = float(cues.get("grabSec", -1.0))
    if 0.0 <= grab_sec < dur - 0.05:
        add_event(L, R, grab_sec, synth_pole_grab(rng), gain=0.82, pan=0.22)

    # Pneumatic air brake hiss & station doors (only when door opening falls within clip duration)
    door_start = float(cues.get("doorOpenStartSec", 999.0))
    door_dur = max(0.8, float(cues.get("doorOpenEndSec", 1000.0)) - door_start)
    if door_start < dur - 0.05:
        hiss_n = int(0.70 * SR)
        ht = np.arange(hiss_n) / SR
        air_hiss = bandpass_noise(hiss_n, 1600, 7200, rng) * np.sin(np.pi * ht / 0.70) * 0.18
        add_event(L, R, max(0.0, door_start - 0.90), air_hiss, gain=0.75, pan=0.0)

        # 7. Payoff: Transit station chime right before sliding pneumatic doors open!
        add_event(L, R, max(0.0, door_start - 0.25), synth_chime(), gain=0.30, pan=-0.15)
        add_event(L, R, door_start, synth_door_hiss(rng, door_dur), gain=0.36, pan=-0.45)

    # Smooth 25ms fade-in/out & soft mastering limiter to -1.5 dBFS
    fade = int(0.025 * SR)
    win = np.linspace(0.0, 1.0, fade)
    L[:fade] *= win; R[:fade] *= win
    L[-fade:] *= win[::-1]; R[-fade:] *= win[::-1]

    # Remove DC offset
    L -= np.mean(L); R -= np.mean(R)
    # Soft saturation + peak normalize to -1.5 dBFS (0.841)
    L = np.tanh(L * 1.35)
    R = np.tanh(R * 1.35)
    peak = max(np.max(np.abs(L)), np.max(np.abs(R))) + 1e-9
    gain = 0.84 / peak
    L *= gain; R *= gain

    interleaved = np.empty(n * 2, dtype=np.int16)
    interleaved[0::2] = np.clip(L * 32767.0, -32767, 32767).astype(np.int16)
    interleaved[1::2] = np.clip(R * 32767.0, -32767, 32767).astype(np.int16)

    # out_path set from CLI arg or default above
    with wave.open(out_path, "wb") as wf:
        wf.setnchannels(2)
        wf.setsampwidth(2)
        wf.setframerate(SR)
        wf.writeframes(interleaved.tobytes())
    print(f"Wrote {out_path} ({dur:.2f}s, {SR} Hz stereo)")

if __name__ == "__main__":
    main()
