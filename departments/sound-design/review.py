"""Interactive HTML SFX Audition & Cue Sheet Bench for the Sound Design Department."""

from __future__ import annotations

from dataclasses import dataclass
import json
from pathlib import Path
from typing import Sequence
import numpy as np
import soundfile as sf

from validate import SfxAudit


@dataclass(frozen=True)
class CueVariant:
    label: str
    rel_path: str
    audit: SfxAudit
    peaks: list[float]


@dataclass(frozen=True)
class CueGroup:
    cue_id: str
    title: str
    category: str
    coupling: str  # "CHASSIS INTERNAL" | "GROUND CRUST" | "HYBRID"
    is_loop: bool
    design_notes: str
    variants: Sequence[CueVariant]


def compute_peaks(wav_path: str | Path, bars: int = 96) -> list[float]:
    data, _ = sf.read(str(wav_path), always_2d=True, dtype="float32")
    mono = np.max(np.abs(data), axis=1)
    if len(mono) == 0:
        return [0.0] * bars
    chunks = np.array_split(mono, bars)
    raw = [float(np.max(c)) if len(c) else 0.0 for c in chunks]
    m = max(raw) or 1.0
    return [round(v / m, 3) for v in raw]


def build_audition_bench(
    cues: Sequence[CueGroup],
    out_dir: str | Path,
    title: str = "Sound Design Audition Bench",
    subtitle: str = "",
) -> tuple[Path, Path]:
    out_p = Path(out_dir)
    out_p.mkdir(parents=True, exist_ok=True)

    # 1. Write CUESHEET.md
    md_lines = [f"# {title}", ""]
    if subtitle:
        md_lines.extend([subtitle, ""])
    md_lines.append("| Cue | Category | Coupling | Loop | Variants | Peak dBFS | LUFS | QA |")
    md_lines.append("|---|---|---|---|---|---|---|---|")
    for c in cues:
        v0 = c.variants[0]
        all_ok = all(v.audit.passed for v in c.variants)
        lufs_s = f"{v0.audit.lufs:.1f}" if v0.audit.lufs is not None else "—"
        md_lines.append(
            f"| **{c.title}** (`{c.cue_id}`) | {c.category} | {c.coupling} | "
            f"{'Yes' if c.is_loop else 'No'} | {len(c.variants)} | "
            f"{v0.audit.peak_dbfs:.1f} | {lufs_s} | {'PASS' if all_ok else 'WARN'} |"
        )
    md_lines.append("")
    cuesheet_path = out_p / "CUESHEET.md"
    cuesheet_path.write_text("\n".join(md_lines), encoding="utf-8")

    # 2. Serialize payload for interactive HTML
    categories = ["All"]
    for c in cues:
        if c.category not in categories:
            categories.append(c.category)

    payload = {
        "title": title,
        "subtitle": subtitle,
        "categories": categories,
        "cues": [
            {
                "id": c.cue_id,
                "title": c.title,
                "category": c.category,
                "coupling": c.coupling,
                "is_loop": c.is_loop,
                "notes": c.design_notes,
                "variants": [
                    {
                        "label": v.label,
                        "src": v.rel_path,
                        "peaks": v.peaks,
                        "audit": v.audit.to_dict(),
                    }
                    for v in c.variants
                ],
            }
            for c in cues
        ],
    }

    html = _HTML_TEMPLATE.replace("__PAYLOAD__", json.dumps(payload))
    review_path = out_p / "review.html"
    review_path.write_text(html, encoding="utf-8")
    return cuesheet_path, review_path


_HTML_TEMPLATE = r"""<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Sound Design Audition Bench</title>
<style>
  :root {
    --bg: #0b0d10;
    --surface: #13171d;
    --panel: #181d25;
    --border: #262e3a;
    --text: #edf2f7;
    --muted: #8b98a8;
    --cyan: #38d9f5;
    --cyan-dim: rgba(56, 217, 245, 0.14);
    --amber: #e8a849;
    --amber-dim: rgba(232, 168, 73, 0.15);
    --ok: #5cd68d;
    --warn: #f08a5d;
  }
  * { box-sizing: border-box; }
  body {
    margin: 0;
    background: var(--bg);
    color: var(--text);
    font-family: -apple-system, BlinkMacSystemFont, "Inter", "Segoe UI", Roboto, sans-serif;
    line-height: 1.45;
  }
  header {
    padding: 24px 32px 18px;
    border-bottom: 1px solid var(--border);
    background: linear-gradient(180deg, #11161d 0%, #0b0d10 100%);
  }
  .kicker {
    font-size: 11px;
    letter-spacing: 0.14em;
    text-transform: uppercase;
    color: var(--cyan);
    font-weight: 600;
  }
  h1 { margin: 4px 0 6px; font-size: 24px; font-weight: 650; }
  .subtitle { color: var(--muted); font-size: 14px; margin: 0; max-width: 780px; }

  .toolbar {
    position: sticky;
    top: 0;
    z-index: 20;
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
    padding: 12px 32px;
    background: rgba(11, 13, 16, 0.94);
    backdrop-filter: blur(8px);
    border-bottom: 1px solid var(--border);
  }
  .tabs { display: flex; flex-wrap: wrap; gap: 8px; }
  .tab {
    background: var(--surface);
    color: var(--muted);
    border: 1px solid var(--border);
    padding: 6px 12px;
    border-radius: 6px;
    cursor: pointer;
    font-size: 13px;
    font-weight: 500;
    transition: all 0.12s;
  }
  .tab:hover { color: var(--text); border-color: #3c485a; }
  .tab.active {
    background: var(--cyan-dim);
    color: var(--cyan);
    border-color: var(--cyan);
  }

  .geophone-sim {
    display: flex;
    align-items: center;
    gap: 12px;
    background: var(--surface);
    border: 1px solid var(--border);
    padding: 7px 14px;
    border-radius: 8px;
    font-size: 12px;
  }
  .geophone-sim label { color: var(--amber); font-weight: 600; letter-spacing: 0.04em; text-transform: uppercase; }
  .geophone-sim input[type="range"] { width: 140px; accent-color: var(--amber); }
  .geophone-readout { font-family: ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--text); min-width: 118px; }

  main {
    padding: 24px 32px 64px;
    display: grid;
    grid-template-columns: repeat(auto-fill, minmax(430px, 1fr));
    gap: 18px;
    max-width: 1560px;
    margin: 0 auto;
  }
  .card {
    background: var(--surface);
    border: 1px solid var(--border);
    border-radius: 10px;
    padding: 16px 18px;
    display: flex;
    flex-direction: column;
    gap: 11px;
    transition: border-color 0.15s;
  }
  .card.playing { border-color: var(--cyan); box-shadow: 0 0 0 1px rgba(56, 217, 245, 0.25); }
  .card-head { display: flex; justify-content: space-between; align-items: flex-start; gap: 10px; }
  .cue-title { font-size: 16px; font-weight: 600; margin: 0; }
  .cue-id { font-family: ui-monospace, Menlo, monospace; font-size: 11px; color: var(--muted); }
  .badges { display: flex; flex-wrap: wrap; gap: 6px; justify-content: flex-end; }
  .badge {
    font-size: 10.5px;
    font-weight: 600;
    letter-spacing: 0.05em;
    padding: 2px 7px;
    border-radius: 4px;
    border: 1px solid var(--border);
    color: var(--muted);
    text-transform: uppercase;
  }
  .badge.chassis { color: var(--cyan); border-color: rgba(56,217,245,0.4); background: var(--cyan-dim); }
  .badge.ground { color: var(--amber); border-color: rgba(232,168,73,0.4); background: var(--amber-dim); }
  .badge.ok { color: var(--ok); border-color: rgba(92,214,141,0.35); }
  .badge.warn { color: var(--warn); border-color: rgba(240,138,93,0.45); }

  .notes { font-size: 13px; color: #b8c4d2; margin: 0; }

  .wave-wrap {
    background: var(--panel);
    border: 1px solid var(--border);
    border-radius: 6px;
    padding: 8px 10px;
    cursor: pointer;
  }
  canvas.wave { width: 100%; height: 46px; display: block; }

  .controls { display: flex; flex-wrap: wrap; align-items: center; gap: 8px; }
  .btn {
    background: #1f2631;
    color: var(--text);
    border: 1px solid #323d4f;
    padding: 6px 12px;
    border-radius: 6px;
    font-size: 12.5px;
    font-weight: 600;
    cursor: pointer;
    transition: all 0.1s;
  }
  .btn:hover { background: #293342; border-color: #4a5a73; }
  .btn.primary { background: var(--cyan); color: #071217; border-color: var(--cyan); }
  .btn.primary:hover { background: #67e4f9; }
  .btn.rr { border-color: rgba(232,168,73,0.5); color: var(--amber); }
  .btn.active-var { border-color: var(--cyan); color: var(--cyan); background: var(--cyan-dim); }

  .metrics {
    display: flex;
    flex-wrap: wrap;
    gap: 12px;
    font-family: ui-monospace, Menlo, monospace;
    font-size: 11px;
    color: var(--muted);
    padding-top: 6px;
    border-top: 1px solid #1e242e;
  }
  .stop-all {
    background: rgba(240, 138, 93, 0.14);
    border: 1px solid rgba(240, 138, 93, 0.45);
    color: var(--warn);
    padding: 6px 12px;
    border-radius: 6px;
    font-size: 12px;
    font-weight: 600;
    cursor: pointer;
  }
</style>
</head>
<body>
<header>
  <div class="kicker">Cartograph · Sound Design Department · Audition Bench</div>
  <h1 id="pageTitle"></h1>
  <p class="subtitle" id="pageSubtitle"></p>
</header>

<div class="toolbar">
  <div class="tabs" id="tabs"></div>
  <div style="display:flex; align-items:center; gap:10px; flex-wrap:wrap;">
    <div class="geophone-sim" title="Simulates lunar crustal low-pass damping from contact_seismic_audio_lib.nim">
      <label for="distSlider">Crust Distance</label>
      <input id="distSlider" type="range" min="0" max="250" value="0" step="5" />
      <span class="geophone-readout" id="distReadout">0m · 18.0 kHz</span>
    </div>
    <button class="stop-all" id="stopAllBtn">Stop All</button>
  </div>
</div>

<main id="grid"></main>

<script>
const DATA = __PAYLOAD__;
document.getElementById("pageTitle").textContent = DATA.title;
document.getElementById("pageSubtitle").textContent = DATA.subtitle;

let audioCtx = null;
let masterFilter = null;
let masterGain = null;
const bufferCache = new Map();
const activeSources = new Set();
let activeCategory = "All";

function ensureAudio() {
  if (!audioCtx) {
    audioCtx = new (window.AudioContext || window.webkitAudioContext)();
    masterFilter = audioCtx.createBiquadFilter();
    masterFilter.type = "lowpass";
    masterFilter.frequency.value = 18000;
    masterGain = audioCtx.createGain();
    masterGain.gain.value = 1.0;
    masterFilter.connect(masterGain);
    masterGain.connect(audioCtx.destination);
  }
  if (audioCtx.state === "suspended") audioCtx.resume();
}

function updateGeophoneFilter() {
  const dist = Number(document.getElementById("distSlider").value);
  // Mirror contact_seismic_audio_lib.nim crustal low-pass damping
  const cutoff = dist === 0 ? 18000 : Math.round(160 + (3200 - 160) * (1 / (1 + dist / 85)));
  const gain = dist === 0 ? 1.0 : Math.max(0.18, 1 / (1 + Math.pow(dist / 24, 1.15)));
  document.getElementById("distReadout").textContent =
    dist === 0 ? "0m · Direct" : `${dist}m · ${cutoff} Hz`;
  if (masterFilter && masterGain) {
    masterFilter.frequency.setTargetAtTime(cutoff, audioCtx.currentTime, 0.02);
    masterGain.gain.setTargetAtTime(gain, audioCtx.currentTime, 0.02);
  }
}
document.getElementById("distSlider").addEventListener("input", updateGeophoneFilter);

async function loadBuffer(url) {
  if (bufferCache.has(url)) return bufferCache.get(url);
  ensureAudio();
  const resp = await fetch(url);
  const arr = await resp.arrayBuffer();
  const buf = await audioCtx.decodeAudioData(arr);
  bufferCache.set(url, buf);
  return buf;
}

function stopAll() {
  for (const item of activeSources) {
    try { item.src.stop(); } catch (_) {}
    item.card.classList.remove("playing");
    if (item.onStop) item.onStop();
  }
  activeSources.clear();
}
document.getElementById("stopAllBtn").addEventListener("click", stopAll);

async function playVariant(cue, variantIdx, cardEl, loopOverride, onStop) {
  ensureAudio();
  const v = cue.variants[variantIdx];
  const buf = await loadBuffer(v.src);
  const src = audioCtx.createBufferSource();
  src.buffer = buf;
  src.loop = loopOverride ?? cue.is_loop;

  // Apply crustal filter only for GROUND CRUST cues when distance > 0
  const dist = Number(document.getElementById("distSlider").value);
  if (cue.coupling === "GROUND CRUST" && dist > 0) {
    src.connect(masterFilter);
  } else {
    src.connect(audioCtx.destination);
  }

  const token = { src, card: cardEl, onStop };
  activeSources.add(token);
  cardEl.classList.add("playing");
  src.onended = () => {
    activeSources.delete(token);
    if (onStop) onStop();
    if (![...activeSources].some(x => x.card === cardEl)) {
      cardEl.classList.remove("playing");
    }
  };
  src.start();
  return token;
}

function drawWave(canvas, peaks, color) {
  const dpr = window.devicePixelRatio || 1;
  const w = canvas.clientWidth || 380;
  const h = canvas.clientHeight || 46;
  canvas.width = w * dpr;
  canvas.height = h * dpr;
  const ctx = canvas.getContext("2d");
  ctx.scale(dpr, dpr);
  ctx.clearRect(0, 0, w, h);
  const mid = h / 2;
  const step = w / peaks.length;
  ctx.fillStyle = color;
  peaks.forEach((p, i) => {
    const bh = Math.max(2, p * (h - 6));
    ctx.fillRect(i * step + 0.5, mid - bh / 2, Math.max(1.5, step - 1.5), bh);
  });
}

function renderTabs() {
  const tabs = document.getElementById("tabs");
  tabs.innerHTML = "";
  DATA.categories.forEach(cat => {
    const b = document.createElement("button");
    b.className = "tab" + (cat === activeCategory ? " active" : "");
    b.textContent = cat;
    b.onclick = () => { activeCategory = cat; renderTabs(); renderGrid(); };
    tabs.appendChild(b);
  });
}

function renderGrid() {
  const grid = document.getElementById("grid");
  grid.innerHTML = "";
  const list = DATA.cues.filter(c => activeCategory === "All" || c.category === activeCategory);

  list.forEach(cue => {
    let selectedVar = 0;
    let rrIndex = 0;
    const card = document.createElement("div");
    card.className = "card";

    const allOk = cue.variants.every(v => v.audit.passed);
    const couplingCls = cue.coupling === "GROUND CRUST" ? "ground" : "chassis";

    card.innerHTML = `
      <div class="card-head">
        <div>
          <h3 class="cue-title">${cue.title}</h3>
          <div class="cue-id">${cue.id} · ${cue.category}</div>
        </div>
        <div class="badges">
          <span class="badge ${couplingCls}">${cue.coupling}</span>
          ${cue.is_loop ? '<span class="badge">LOOP</span>' : ''}
          <span class="badge ${allOk ? 'ok' : 'warn'}">${allOk ? 'QA PASS' : 'QA WARN'}</span>
        </div>
      </div>
      <p class="notes">${cue.notes}</p>
      <div class="wave-wrap" title="Click to audition"><canvas class="wave"></canvas></div>
      <div class="controls"></div>
      <div class="metrics"></div>
    `;

    const canvas = card.querySelector("canvas.wave");
    const waveWrap = card.querySelector(".wave-wrap");
    const controls = card.querySelector(".controls");
    const metrics = card.querySelector(".metrics");

    function refreshVariantView() {
      const v = cue.variants[selectedVar];
      const col = cue.coupling === "GROUND CRUST" ? "#e8a849" : "#38d9f5";
      drawWave(canvas, v.peaks, col);
      const a = v.audit;
      const lufsStr = a.lufs !== null ? `${a.lufs} LUFS` : `RMS ${a.rms_dbfs} dB`;
      const seamStr = a.seam_jump !== null ? `<span>Seam Δ ${a.seam_jump}</span>` : "";
      metrics.innerHTML = `
        <span>${a.duration_s}s</span>
        <span>Peak ${a.peak_dbfs} dBFS</span>
        <span>${lufsStr}</span>
        <span>Centroid ${Math.round(a.centroid_hz)} Hz</span>
        ${seamStr}
      `;
      controls.querySelectorAll(".var-btn").forEach((b, i) => {
        b.classList.toggle("active-var", i === selectedVar);
      });
    }

    let activeLoopToken = null;
    const playBtn = document.createElement("button");
    playBtn.className = "btn primary";
    playBtn.textContent = cue.is_loop ? "▶ Loop" : "▶ Play";

    function resetLoopBtn() {
      activeLoopToken = null;
      if (cue.is_loop) {
        playBtn.textContent = "▶ Loop";
        playBtn.style.background = "";
        playBtn.style.borderColor = "";
        playBtn.style.color = "";
      }
    }

    async function togglePlay() {
      if (cue.is_loop && activeLoopToken) {
        const tok = activeLoopToken;
        resetLoopBtn();
        try { tok.src.stop(); } catch (_) {}
        activeSources.delete(tok);
        card.classList.remove("playing");
        return;
      }
      if (cue.is_loop) {
        playBtn.textContent = "■ Stop";
        playBtn.style.background = "var(--warn)";
        playBtn.style.borderColor = "var(--warn)";
        playBtn.style.color = "#0b0d10";
        activeLoopToken = await playVariant(cue, selectedVar, card, true, resetLoopBtn);
      } else {
        playVariant(cue, selectedVar, card);
      }
    }

    playBtn.onclick = togglePlay;
    controls.appendChild(playBtn);

    if (cue.variants.length > 1) {
      const rrBtn = document.createElement("button");
      rrBtn.className = "btn rr";
      rrBtn.textContent = `↻ Round-Robin (${cue.variants.length})`;
      rrBtn.onclick = () => {
        selectedVar = rrIndex % cue.variants.length;
        rrIndex++;
        refreshVariantView();
        playVariant(cue, selectedVar, card, false);
      };
      controls.appendChild(rrBtn);

      cue.variants.forEach((v, idx) => {
        const vb = document.createElement("button");
        vb.className = "btn var-btn";
        vb.textContent = v.label;
        vb.onclick = () => {
          selectedVar = idx;
          refreshVariantView();
          playVariant(cue, idx, card);
        };
        controls.appendChild(vb);
      });
    }

    waveWrap.onclick = togglePlay;
    grid.appendChild(card);
    requestAnimationFrame(refreshVariantView);
  });
}

renderTabs();
renderGrid();
</script>
</body>
</html>
"""
