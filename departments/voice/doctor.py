#!/usr/bin/env python3
"""Cartograph Voice Department Doctor: verifies ROCm GPU, neural TTS runtimes, ffmpeg, and Nim."""
from __future__ import annotations
import json, shutil, sys
from pathlib import Path

DEPT_DIR = Path(__file__).resolve().parent
sys.path.insert(0, str(DEPT_DIR))
from grok_tts import GrokTtsError, list_voices, load_local_env, xai_api_key  # noqa: E402


def check_transformers_version() -> tuple[bool, str]:
    """qwen_tts 0.1.1 requires transformers 4.x (specifically 4.57.3); transformers 5.x breaks talker EOS/masking."""
    try:
        import transformers
        ver = getattr(transformers, "__version__", "unknown")
        major = int(ver.split(".")[0]) if ver and ver[0].isdigit() else 0
        return (major == 4), ver
    except Exception as e:
        return False, f"error:{e}"


def ensure_librosa_compat() -> str:
    """Install a pure-NumPy/SciPy librosa shim ONLY if real librosa.filters.mel fails numba/NumPy 2.5."""
    try:
        from librosa.filters import mel as _m  # noqa: F401
        return "native"
    except Exception:
        for k in list(sys.modules.keys()):
            if k == "librosa" or k.startswith("librosa."):
                del sys.modules[k]

    import types
    import numpy as np
    import soundfile as sf
    from scipy.signal import resample_poly
    from math import gcd

    def _hz_to_mel_slaney(freqs):
        freqs = np.asanyarray(freqs, dtype=np.float64)
        f_min = 0.0
        f_sp = 200.0 / 3.0
        mels = (freqs - f_min) / f_sp
        min_log_hz = 1000.0
        min_log_mel = (min_log_hz - f_min) / f_sp
        logstep = np.log(6.4) / 27.0
        if freqs.ndim:
            log_t = freqs >= min_log_hz
            mels[log_t] = min_log_mel + np.log(freqs[log_t] / min_log_hz) / logstep
        elif freqs >= min_log_hz:
            mels = min_log_mel + np.log(freqs / min_log_hz) / logstep
        return mels

    def _mel_to_hz_slaney(mels):
        mels = np.asanyarray(mels, dtype=np.float64)
        f_min = 0.0
        f_sp = 200.0 / 3.0
        freqs = f_min + f_sp * mels
        min_log_hz = 1000.0
        min_log_mel = (min_log_hz - f_min) / f_sp
        logstep = np.log(6.4) / 27.0
        if mels.ndim:
            log_t = mels >= min_log_mel
            freqs[log_t] = min_log_hz * np.exp(logstep * (mels[log_t] - min_log_mel))
        elif mels >= min_log_mel:
            freqs = min_log_hz * np.exp(logstep * (mels - min_log_mel))
        return freqs

    def mel(*, sr=22050, n_fft=2048, n_mels=128, fmin=0.0, fmax=None, htk=False, norm="slaney", dtype=np.float32):
        if fmax is None:
            fmax = float(sr) / 2.0
        n_mels = int(n_mels)
        weights = np.zeros((n_mels, int(1 + n_fft // 2)), dtype=np.float64)
        fftfreqs = np.fft.rfftfreq(n=int(n_fft), d=1.0 / float(sr))
        if htk:
            hz2m = lambda f: 2595.0 * np.log10(1.0 + np.asanyarray(f) / 700.0)
            m2hz = lambda m: 700.0 * (10.0 ** (np.asanyarray(m) / 2595.0) - 1.0)
        else:
            hz2m, m2hz = _hz_to_mel_slaney, _mel_to_hz_slaney
        mel_f = m2hz(np.linspace(hz2m(fmin), hz2m(fmax), n_mels + 2))
        fdiff = np.diff(mel_f)
        ramps = np.subtract.outer(mel_f, fftfreqs)
        for i in range(n_mels):
            lower = -ramps[i] / (fdiff[i] + 1e-12)
            upper = ramps[i + 2] / (fdiff[i + 1] + 1e-12)
            weights[i] = np.maximum(0.0, np.minimum(lower, upper))
        if norm == "slaney":
            enorm = 2.0 / (mel_f[2 : n_mels + 2] - mel_f[:n_mels] + 1e-12)
            weights *= enorm[:, np.newaxis]
        return weights.astype(dtype)

    def resample(*, y, orig_sr, target_sr, **kwargs):
        orig_sr, target_sr = int(orig_sr), int(target_sr)
        if orig_sr == target_sr:
            return np.asarray(y, dtype=np.float32)
        g = gcd(orig_sr, target_sr)
        out = resample_poly(np.asarray(y, dtype=np.float64), target_sr // g, orig_sr // g, axis=-1)
        return out.astype(np.float32)

    def load(path, *, sr=22050, mono=True, offset=0.0, duration=None, dtype=np.float32, **kwargs):
        data, file_sr = sf.read(str(path), dtype="float32", always_2d=False)
        if mono and data.ndim > 1:
            data = np.mean(data, axis=1)
        if offset > 0.0:
            data = data[int(offset * file_sr) :]
        if duration is not None:
            data = data[: int(duration * file_sr)]
        if sr is not None and int(sr) != int(file_sr):
            data = resample(y=data, orig_sr=file_sr, target_sr=int(sr))
            file_sr = int(sr)
        return np.asarray(data, dtype=dtype), int(file_sr)

    import importlib.machinery
    lib_mod = types.ModuleType("librosa")
    flt_mod = types.ModuleType("librosa.filters")
    lib_mod.__spec__ = importlib.machinery.ModuleSpec("librosa", None, is_package=True)
    lib_mod.__path__ = []
    flt_mod.__spec__ = importlib.machinery.ModuleSpec("librosa.filters", None)
    flt_mod.mel = mel
    lib_mod.filters = flt_mod
    lib_mod.load = load
    lib_mod.resample = resample
    sys.modules["librosa"] = lib_mod
    sys.modules["librosa.filters"] = flt_mod
    return "pure-numpy-shim"


def main() -> int:
    load_local_env()
    cfg = json.loads((DEPT_DIR / "workstation.json").read_text())
    ok = True
    print(f"=== Voice Department Doctor ({DEPT_DIR}) ===")
    print("  [OK] frontier TTS default: gemini (select Grok with --provider grok or backend = tbGrokTts)")
    for exe in ("nim", "ffmpeg", "python3", "gemini-api"):
        p = shutil.which(exe)
        print(f"  [{'OK' if p else 'WARN' if exe == 'gemini-api' else 'MISSING'}] {exe}: {p or 'not found'}")
        if not p and exe != "gemini-api":
            ok = False

    gemini_ready = False
    if shutil.which("gemini-api"):
        import subprocess
        try:
            r = subprocess.run(["gemini-api", "whoami"], capture_output=True, text=True, timeout=5)
            gemini_ready = ("[keyring]" in r.stdout) or ("[env]" in r.stdout) or ("[config]" in r.stdout)
            print(f"  [{'OK' if gemini_ready else 'NOTE'}] gemini-api auth: {'authenticated (gemini-3.8-flash-tts ready)' if gemini_ready else 'keyring hidden in sandbox (run outside sandbox for Gemini TTS)'}")
        except Exception as e:
            print(f"  [NOTE] gemini-api whoami: {e}")
    else:
        print("  [NOTE] Gemini TTS: gemini-api not found (optional if you render with Grok)")

    grok_key = xai_api_key()
    if grok_key:
        print("  [OK] Grok TTS: XAI_API_KEY is set (value hidden)")
    else:
        print("  [NOTE] Grok TTS: XAI_API_KEY is not set (optional; Gemini remains the default)")
    print(f"  [{'OK' if gemini_ready else 'NOTE'}] provider gemini: {'ready' if gemini_ready else 'needs gemini-api auth'}")
    print(f"  [{'OK' if grok_key else 'NOTE'}] provider grok: {'key present' if grok_key else 'set XAI_API_KEY to enable'}")

    if "--grok" in sys.argv:
        if not grok_key:
            print("  [NOTE] --grok skipped: XAI_API_KEY is not set")
        else:
            try:
                voices = list_voices()
                ids = [str(v.get("voice_id") or v.get("id") or "") for v in voices]
                ids = [v for v in ids if v]
                preview = ", ".join(ids[:12])
                extra = f" (+{len(ids) - 12} more)" if len(ids) > 12 else ""
                print(f"  [OK] Grok voices ({len(ids)}): {preview}{extra}")
            except GrokTtsError as e:
                print(f"  [WARN] Grok voice list: {e}")

    shim = ensure_librosa_compat()
    print(f"  [OK] librosa mode: {shim}")

    tf_ok, tf_ver = check_transformers_version()
    print(f"  [{'OK' if tf_ok else 'WARN'}] transformers=={tf_ver} (qwen_tts requires 4.57.3 via --system-site-packages overlay venv)")

    for pkg in ("numpy", "scipy", "soundfile", "faster_whisper"):
        try:
            __import__(pkg)
            print(f"  [OK] python:{pkg}")
        except Exception as e:
            print(f"  [MISSING] python:{pkg}: {e}")
            ok = False

    # Lightweight spec checks (avoid heavy ROCm init during fast doctor runs unless --gpu)
    import importlib.util
    for pkg in ("torch", "qwen_tts", "f5_tts"):
        spec = importlib.util.find_spec(pkg)
        print(f"  [{'OK' if spec else 'WARN'}] python:{pkg}: {'installed' if spec else 'not found'}")
        if pkg in ("torch", "qwen_tts") and not spec:
            ok = False

    if "--gpu" in sys.argv:
        import torch
        print(f"  [GPU] torch={torch.__version__} cuda={torch.cuda.is_available()} devices={torch.cuda.device_count()}")
        import qwen_tts  # noqa: F401
        print("  [OK] qwen_tts imported cleanly!")

    hf_hub = Path.home() / ".cache/huggingface/hub"
    if hf_hub.exists():
        for k, mid in cfg["models"].items():
            if "/" in mid:
                d = hf_hub / ("models--" + mid.replace("/", "--"))
                print(f"  [{'CACHED' if d.exists() else 'REMOTE'}] {k}: {mid}")
    else:
        print("  [NOTE] HF cache symlink not visible in current sandbox (run render outside sandbox if needed)")

    print("STATUS:", "READY" if ok else "INCOMPLETE")
    return 0 if ok else 1


if __name__ == "__main__":
    raise SystemExit(main())
