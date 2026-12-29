"""Audit the final encounter and extract its synchronized stereo cut."""
from pathlib import Path
import json
import sys

import soundfile as sf

from check_leeward import dynamics
from gossamer_cut import link, read, PAST
from spindle_cut import audit_media, audit_sfx, check, dsp, encode, stereo


def encounter(flight, edit, out):
    info = dynamics(flight, hook=True)
    start = PAST * 2000
    frames = 240 - PAST
    source = read(edit, "events")
    caught = [e for e in source["impacts"] if e["tick"] >= start]
    check(caught == read(flight, "events")["impacts"][-2:], "Wrong take in the mix")
    audio, rate = sf.read(edit/"silk.wav")
    check(rate == 48000 and audio.shape == (480000, 2), "Expected a ten-second stereo cut")
    out.mkdir()
    # Retain the listener dissolve and propagated sound from the preceding angle.
    wav = dsp.save_wav(out/"silk.wav", dsp.apply_edge_fades(audio[start:].T.copy(), 45, 0))
    audit = audit_sfx(wav)
    check(audit.passed, str(audit))
    cues = dict(rate=rate, samples=frames*2000,
                impacts=[dict(e, tick=e["tick"]-start) for e in caught])
    hits = [dict(h, tick=h["tick"]-start, arrival=h["arrival"]-start)
            for h in read(edit, "mix")["arrivals"] if h["tick"] >= start]
    (out/"events.json").write_text(json.dumps(cues))
    (out/"mix.json").write_text(json.dumps(dict(audio={**audit.to_dict(), "path":wav.name},
                                               arrivals=hits), indent=2))
    replay = out/"replay"
    replay.mkdir()
    sampled = (239, 203, 162, 184, 197, 208, 220)
    for i in range(PAST, 240):
        link(flight, out, i-PAST, i)
        if i in sampled:
            link(flight/"replay", replay, i-PAST, i)
            for target, folder in ((out, flight), (replay, flight/"replay")):
                (target/f"{i-PAST:04}.lin").symlink_to((folder/f"{i:04}.lin").resolve(strict=True))
    encode(out)
    stills = (162, 174, 186, 190, 194, 196, 197, 198, 199, 200, 201, 203, 205, 207,
              208, 210, 212, 215, 220, 224, 228, 233, 236, 239)
    report, _, pcm = audit_media(out, replay, "silk", frames, [i-PAST for i in stills],
                                 [i-PAST for i in sampled], "mix.json", 2)
    report.update(channel_correlations=stereo(out, pcm), source_start=start,
                  source_dynamics=info)
    (out/"verification.json").write_text(json.dumps(report, indent=2)+"\n")
    print("PASS", info["shared_steps"], "shared steps,", frames, "frames,", audit.lufs, "LUFS")


if __name__ == "__main__":
    encounter(*map(Path, sys.argv[1:]))
