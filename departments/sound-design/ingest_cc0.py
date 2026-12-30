#!/usr/bin/env python3
"""Reproducible CC0 / Public Domain Real-Microphone Foley Pack Ingestor & QA Gate.

Downloads studio & field recordings listed in `foley_sources_cc0.json` from verified
CC0 / Public Domain sources:
  - BigSoundBank.com (Joseph SARDIN): verifies explicit `CC0 (public domain)` badge on
    each sound's page before downloading lossless FLAC (or OGG fallback).
  - Wikimedia Commons: queries the MediaWiki API and hard-rejects any file whose
    `LicenseShortName` is not strictly CC0 or Public Domain.

Slices & cleans each clip into a 48 kHz dry mono 16-bit PCM WAV under
`foley_lib/cc0/<pack>/<id>.wav`, runs `validate.py`, and generates
`foley_lib/cc0/catalog.json` + `PROVENANCE.md`.

Also scans optional non-redistributable local packs (e.g. Sonniss GDC or personal mic
recordings) placed under `foley_lib/local/`.

Usage:
    python3 departments/sound-design/ingest_cc0.py
    python3 departments/sound-design/ingest_cc0.py --scan-local
"""
from __future__ import annotations

import argparse
import hashlib
import json
import re
import subprocess
import sys
import tempfile
import time
import urllib.parse
import urllib.request
from pathlib import Path

import numpy as np
from scipy import signal
import soundfile as sf

DEPT = Path(__file__).resolve().parent
sys.path.insert(0, str(DEPT))
from validate import audit_sfx  # noqa: E402

SR = 48000
UA = "NimAnimationFoleyIngest/1.1 (https://github.com/nim-animation; CC0-verified-foley-tool) Python-urllib/3"
ALLOWED_LICENSES = {"cc0", "cc0 1.0", "public domain", "pd", "pd-self", "pd-user"}


def api_query(params: dict) -> dict:
    url = "https://commons.wikimedia.org/w/api.php?" + urllib.parse.urlencode({**params, "format": "json"})
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    with urllib.request.urlopen(req, timeout=25) as r:
        return json.loads(r.read())


def strip_html(s: str) -> str:
    return re.sub(r"<[^>]+>", "", s or "").strip()


def fetch_commons_meta(titles: list[str]) -> dict[str, dict]:
    out: dict[str, dict] = {}
    if not titles:
        return out
    for i in range(0, len(titles), 35):
        chunk = titles[i : i + 35]
        data = api_query({
            "action": "query",
            "titles": "|".join(chunk),
            "prop": "imageinfo",
            "iiprop": "url|size|extmetadata|mime|sha1",
        })
        norm = {n["from"]: n["to"] for n in data.get("query", {}).get("normalized", [])}
        pages = data.get("query", {}).get("pages", {})
        by_title = {}
        for _, p in pages.items():
            if "missing" in p:
                continue
            ii = (p.get("imageinfo") or [{}])[0]
            meta = ii.get("extmetadata") or {}
            by_title[p["title"]] = {
                "title": p["title"],
                "url": ii.get("url", ""),
                "descriptionurl": ii.get("descriptionurl", ""),
                "mime": ii.get("mime", ""),
                "size": ii.get("size", 0),
                "license_short": strip_html((meta.get("LicenseShortName") or {}).get("value", "")),
                "license_url": strip_html((meta.get("LicenseUrl") or {}).get("value", "")),
                "artist": strip_html((meta.get("Artist") or {}).get("value", "")) or "Public domain contributor",
            }
        for orig in chunk:
            key = norm.get(orig, orig)
            if key in by_title:
                out[orig] = by_title[key]
    return out


def fetch_bsb_meta(items: list[tuple[str, str]]) -> dict[str, dict]:
    """Programmatically verifies BigSoundBank CC0 badge & finds lossless FLAC or OGG URL."""
    out: dict[str, dict] = {}
    for sid, slug in items:
        key = f"bsb:{sid}"
        if key in out:
            continue
        page_url = f"https://bigsoundbank.com/{slug}-s{sid}.html"
        req = urllib.request.Request(page_url, headers={"User-Agent": UA})
        html = ""
        for attempt in range(3):
            try:
                with urllib.request.urlopen(req, timeout=20) as r:
                    html = r.read().decode("utf-8", "ignore")
                break
            except Exception:
                if attempt == 2:
                    raise
                time.sleep(1.0 * (attempt + 1))

        if not re.search(r"CC0\s*\(public domain\)", html, re.I):
            raise RuntimeError(
                f"LICENSE REJECTED for BigSoundBank {sid} ({slug}): page does not explicitly state CC0 (public domain)!"
            )

        flacs = re.findall(r"UPLOAD/flac/\d+\.flac", html)
        oggs = re.findall(r"UPLOAD/ogg/\d+\.ogg", html)
        if flacs:
            dl_url = "https://bigsoundbank.com/" + flacs[0]
        elif oggs:
            dl_url = "https://bigsoundbank.com/" + oggs[0]
        else:
            raise RuntimeError(f"No FLAC or OGG download URL found on {page_url}")

        m_title = re.search(r"<title>(.*?)</title>", html, re.S)
        clean_title = strip_html(m_title.group(1)).split("—")[0].strip() if m_title else f"{slug} (#{sid})"
        out[key] = {
            "title": f"BSB #{sid}: {clean_title}",
            "url": dl_url,
            "descriptionurl": page_url,
            "license_short": "CC0 1.0",
            "artist": "Joseph SARDIN (BigSoundBank.com)",
        }
        time.sleep(0.15)
    return out


def download_cached(url: str, cache_dir: Path, safe_name: str) -> Path:
    cache_dir.mkdir(parents=True, exist_ok=True)
    ext = Path(urllib.parse.urlparse(url).path).suffix or ".bin"
    dest = cache_dir / f"{safe_name}{ext}"
    if dest.exists() and dest.stat().st_size > 256:
        return dest
    req = urllib.request.Request(url, headers={"User-Agent": UA})
    for attempt in range(3):
        try:
            with urllib.request.urlopen(req, timeout=45) as r:
                raw = r.read()
            tmp = dest.with_suffix(dest.suffix + ".tmp")
            tmp.write_bytes(raw)
            tmp.replace(dest)
            time.sleep(0.20)
            return dest
        except Exception:
            if attempt == 2:
                raise
            time.sleep(1.5 * (attempt + 1))
    return dest


def decode_48k_mono(src_path: Path) -> np.ndarray:
    with tempfile.NamedTemporaryFile(suffix=".wav", delete=False) as tf:
        tmp_wav = Path(tf.name)
    try:
        subprocess.run(
            ["ffmpeg", "-y", "-v", "error", "-i", str(src_path), "-ac", "1", "-ar", str(SR), "-c:a", "pcm_f32le", str(tmp_wav)],
            check=True,
        )
        data, sr = sf.read(str(tmp_wav), dtype="float64")
        assert sr == SR
        return np.asarray(data, dtype=np.float64)
    finally:
        tmp_wav.unlink(missing_ok=True)


def auto_find_peak_window(x: np.ndarray, dur_s: float, pre_s: float = 0.015) -> tuple[int, int]:
    """Finds the crispest high-energy transient window inside a raw recording."""
    n = len(x)
    win = min(n, max(int(0.05 * SR), int(round(dur_s * SR))))
    if n <= win:
        return 0, n
    pk = int(np.argmax(np.abs(x)))
    start = max(0, pk - int(round(pre_s * SR)))
    end = min(n, start + win)
    start = max(0, end - win)
    return start, end


def auto_find_rms_window(x: np.ndarray, dur_s: float) -> tuple[int, int]:
    """Finds the highest sustained-energy window (ideal for scrapes, engines, skids, beds)."""
    n = len(x)
    win = min(n, max(int(0.10 * SR), int(round(dur_s * SR))))
    if n <= win:
        return 0, n
    hop = int(0.05 * SR)
    sq = x * x
    cs = np.concatenate([[0.0], np.cumsum(sq)])
    best_i = 0
    best_e = -1.0
    for i in range(0, n - win + 1, hop):
        e = float(cs[i + win] - cs[i])
        if e > best_e:
            best_e = e
            best_i = i
    return best_i, best_i + win


def process_atom(raw: np.ndarray, spec: dict) -> np.ndarray:
    dur_s = float(spec.get("dur_s", 1.2))
    start_spec = spec.get("start_s", 0.0)
    if start_spec == "auto_peak":
        i0, i1 = auto_find_peak_window(raw, dur_s, pre_s=float(spec.get("pre_s", 0.015)))
    elif start_spec == "auto_rms":
        i0, i1 = auto_find_rms_window(raw, dur_s)
    elif start_spec == "full":
        i0, i1 = 0, min(len(raw), int(round(dur_s * SR))) if "dur_s" in spec else len(raw)
    else:
        i0 = max(0, int(round(float(start_spec) * SR)))
        i1 = min(len(raw), i0 + int(round(dur_s * SR)))
        if i1 - i0 < int(0.04 * SR):
            i0, i1 = 0, min(len(raw), int(round(dur_s * SR)))

    y = raw[i0:i1].copy()
    if len(y) < 64:
        raise ValueError(f"Empty slice for {spec['id']}")

    # Remove DC + apply high-pass / optional low-pass
    y -= float(np.mean(y))
    hp_hz = float(spec.get("hp_hz", 35.0))
    lp_hz = float(spec.get("lp_hz", 0.0))
    if hp_hz > 15.0:
        sos = signal.butter(2, hp_hz, "highpass", fs=SR, output="sos")
        y = signal.sosfiltfilt(sos, y)
    if lp_hz > 100.0 and lp_hz < SR * 0.45:
        sos = signal.butter(2, lp_hz, "lowpass", fs=SR, output="sos")
        y = signal.sosfiltfilt(sos, y)

    # Raised-cosine edges (or loop crossfade)
    is_loop = bool(spec.get("is_loop", False))
    if is_loop and len(y) > int(0.6 * SR):
        xf = min(len(y) // 4, int(0.40 * SR))
        fade = np.sin(np.linspace(0.0, np.pi / 2.0, xf)) ** 2
        body = y[xf:-xf]
        seam = y[-xf:] * (1.0 - fade) + y[:xf] * fade
        y = np.concatenate([seam, body])
        # Guarantee zero seam discontinuity between y[-1] and y[0]
        k = min(64, len(y) // 8)
        mid = 0.5 * (y[0] + y[-1])
        ramp = np.linspace(1.0, 0.0, k)
        y[:k] += (mid - y[0]) * ramp
        y[-k:] += (mid - y[-1]) * ramp[::-1]
    else:
        fi = min(len(y) // 3, max(4, int(round(float(spec.get("fade_in_ms", 3.0)) * 1e-3 * SR))))
        fo = min(len(y) // 3, max(16, int(round(float(spec.get("fade_out_ms", 28.0)) * 1e-3 * SR))))
        y[:fi] *= np.sin(np.linspace(0.0, np.pi / 2.0, fi)) ** 2
        y[-fo:] *= np.sin(np.linspace(np.pi / 2.0, 0.0, fo)) ** 2

    # Normalize to -1.5 dBFS
    peak = float(np.max(np.abs(y)))
    if peak < 1e-6:
        raise ValueError(f"Near-silent slice for {spec['id']}")
    target_peak = 10.0 ** (-1.5 / 20.0)
    y = np.clip(y * (target_peak / peak), -0.95, 0.95)
    return y


def ingest_cc0(manifest_path: Path, out_root: Path, cache_dir: Path) -> None:
    manifest = json.loads(manifest_path.read_text())
    entries = manifest["atoms"]

    commons_titles = sorted({e["commons_title"] for e in entries if e.get("source", "wikimedia") == "wikimedia"})
    bsb_items = sorted({(str(e["bsb_id"]), e["bsb_slug"]) for e in entries if e.get("source") == "bigsoundbank"})

    meta_map: dict[str, dict] = {}
    if commons_titles:
        print(f"Querying Wikimedia Commons API for {len(commons_titles)} recordings...")
        cm = fetch_commons_meta(commons_titles)
        for title in commons_titles:
            if title not in cm:
                raise RuntimeError(f"Wikimedia Commons file not found: {title}")
            lic = cm[title]["license_short"].strip().lower()
            if lic not in ALLOWED_LICENSES:
                raise RuntimeError(
                    f"LICENSE REJECTED for '{title}': got '{cm[title]['license_short']}', "
                    f"expected strictly CC0 or Public Domain!"
                )
        meta_map.update(cm)

    if bsb_items:
        print(f"Verifying BigSoundBank CC0 badges for {len(bsb_items)} studio recordings...")
        meta_map.update(fetch_bsb_meta(bsb_items))

    # Clean stale WAVs in out_root so catalog always matches manifest exactly
    if out_root.exists():
        for old_wav in out_root.rglob("*.wav"):
            old_wav.unlink()
    out_root.mkdir(parents=True, exist_ok=True)

    packs: dict[str, list[str]] = {}
    prov_rows: list[str] = []
    decoded_cache: dict[str, np.ndarray] = {}
    failed = 0

    for spec in entries:
        atom_id = spec["id"]
        pack = spec["pack"]
        src_kind = spec.get("source", "wikimedia")
        if src_kind == "bigsoundbank":
            key = f"bsb:{spec['bsb_id']}"
            safe = f"bsb_{spec['bsb_id']}_{re.sub(r'[^a-zA-Z0-9_-]+', '_', spec['bsb_slug'])[:50]}"
        else:
            key = spec["commons_title"]
            safe = re.sub(r"[^a-zA-Z0-9_-]+", "_", key.replace("File:", ""))[:80]

        info = meta_map[key]
        if key not in decoded_cache:
            raw_path = download_cached(info["url"], cache_dir, safe)
            decoded_cache[key] = decode_48k_mono(raw_path)

        y = process_atom(decoded_cache[key], spec)
        pack_dir = out_root / pack
        pack_dir.mkdir(parents=True, exist_ok=True)
        out_wav = pack_dir / f"{atom_id}.wav"
        sf.write(str(out_wav), y, SR, subtype="PCM_16")
        sha = hashlib.sha256(out_wav.read_bytes()).hexdigest()[:16]

        audit = audit_sfx(out_wav, is_loop=bool(spec.get("is_loop", False)), allow_tonal=bool(spec.get("allow_tonal", False)))
        status = "OK" if audit.passed else f"WARN({'; '.join(audit.warnings)})"
        if not audit.passed:
            failed += 1
        print(f"  [{status:4s}] {pack}/{atom_id}.wav  ({audit.duration_s:.2f}s, {audit.peak_dbfs:.1f} dBFS, tonality={audit.tonality_db:.1f} dB) <- {info['title']} [{info['license_short']}]")

        packs.setdefault(pack, []).append(atom_id)
        prov_rows.append(
            f"| `{pack}/{atom_id}` | [{info['title']}]({info['descriptionurl'] or info['url']}) | "
            f"{info['artist'][:50]} | **{info['license_short']}** | `{sha}` |"
        )

    catalog = {
        "sample_rate": SR,
        "license": "CC0-1.0 / Public Domain (programmatically verified before download)",
        "packs": {
            p: {"count": len(atoms), "atoms": atoms}
            for p, atoms in sorted(packs.items())
        },
    }
    (out_root / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n")

    prov_md = [
        "# Verified CC0 / Public Domain Studio & Field Foley Pack Provenance",
        "",
        "Generated automatically by `departments/sound-design/ingest_cc0.py`.",
        "Every source recording below was programmatically verified to carry a **CC0 1.0** or **Public Domain** license before download.",
        "",
        "| Atom | Source Recording | Author | Verified License | WAV SHA-256 (16) |",
        "|---|---|---|---|---|",
        *prov_rows,
        "",
    ]
    (out_root / "PROVENANCE.md").write_text("\n".join(prov_md))
    print(f"\nDone: {len(entries)} verified CC0/PD atoms written to {out_root} ({failed} QA warnings).")


def scan_local(local_root: Path) -> None:
    """Indexes optional local non-redistributable packs (e.g. Sonniss GDC or own mic recordings)."""
    local_root.mkdir(parents=True, exist_ok=True)
    packs: dict[str, list[str]] = {}
    for wav in sorted(local_root.rglob("*.wav")):
        rel = wav.relative_to(local_root)
        pack = rel.parts[0] if len(rel.parts) > 1 else "misc"
        packs.setdefault(pack, []).append(wav.stem)
    catalog = {
        "sample_rate": SR,
        "license": "Local user-supplied pack (gitignored; check pack EULA)",
        "packs": {p: {"count": len(a), "atoms": a} for p, a in sorted(packs.items())},
    }
    (local_root / "catalog.json").write_text(json.dumps(catalog, indent=2) + "\n")
    total = sum(len(a) for a in packs.values())
    print(f"Indexed {total} local WAVs across {len(packs)} packs under {local_root}.")


def main() -> None:
    ap = argparse.ArgumentParser(description="Ingest verified CC0/PD real-microphone foley pack.")
    ap.add_argument("--manifest", type=Path, default=DEPT / "foley_sources_cc0.json")
    ap.add_argument("--out", type=Path, default=DEPT / "foley_lib" / "cc0")
    ap.add_argument("--cache", type=Path, default=DEPT / ".cc0_cache")
    ap.add_argument("--scan-local", action="store_true", help="Only index optional foley_lib/local/ WAVs.")
    args = ap.parse_args()

    if args.scan_local:
        scan_local(DEPT / "foley_lib" / "local")
    else:
        ingest_cc0(args.manifest, args.out, args.cache)


if __name__ == "__main__":
    main()
