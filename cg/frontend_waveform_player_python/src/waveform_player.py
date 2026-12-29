"""Self-contained mirrored acoustic waveform player HTML/CSS/JS renderer."""

from __future__ import annotations

from dataclasses import dataclass
import html
import json
from typing import Sequence


@dataclass(frozen=True)
class PlayerMarker:
    """A clickable timeline jump marker on a track."""

    name: str
    start_s: float
    end_s: float


@dataclass(frozen=True)
class NoteItem:
    """A single label/value row inside a track's collapsible notes list."""

    label: str
    value: str
    status: str = "neutral"  # "neutral" | "ok" | "warn"


@dataclass(frozen=True)
class PlayerTrack:
    """Input record for one waveform player card."""

    title: str
    audio_src: str
    duration_s: float
    waveform_samples: Sequence[float]
    markers: Sequence[PlayerMarker] = ()
    notes: Sequence[NoteItem] = ()
    notes_label: str = "Notes"
    notes_status: str = "ok"  # "ok" | "warn" | "neutral"


@dataclass(frozen=True)
class WaveformTheme:
    """CSS custom property theme tokens for the waveform player page."""

    bg: str = "#090e1a"
    surface: str = "#111827"
    panel: str = "#0b1120"
    border: str = "#1f2937"
    border_subtle: str = "#1e293b"
    text: str = "#e2e8f0"
    muted: str = "#94a3b8"
    subtle: str = "#64748b"
    accent_start: str = "#38bdf8"
    accent_end: str = "#818cf8"
    unplayed: str = "#334155"
    ok: str = "#4ade80"
    warn: str = "#fbbf24"
    radius: str = "14px"
    font_family: str = "system-ui, -apple-system, sans-serif"


def resample_waveform(samples: Sequence[float], target_bars: int = 160) -> list[float]:
    """Resample envelope/RMS values into *target_bars* normalized [0.04..1.0] heights."""
    if target_bars <= 0:
        raise ValueError("target_bars must be positive")
    if not samples:
        return [0.08] * target_bars
    n = len(samples)
    bars: list[float] = []
    for i in range(target_bars):
        lo = int(i * n / target_bars)
        hi = max(lo + 1, int((i + 1) * n / target_bars))
        chunk = samples[lo:hi]
        bars.append(max((abs(v) for v in chunk), default=0.0))
    peak = max(max(bars), 1e-6)
    return [round(max(0.04, (v / peak) ** 0.78), 4) for v in bars]


def _fmt_time(sec: float) -> str:
    mins = int(max(0.0, sec) // 60)
    rem = int(max(0.0, sec) % 60)
    return f"{mins}:{rem:02d}"


def render_waveform_page(
    tracks: Sequence[PlayerTrack],
    page_title: str = "Audio Review",
    theme: WaveformTheme | None = None,
    bar_count: int = 160,
    default_volume: float = 0.9,
) -> str:
    """Render a complete standalone HTML page with mirrored waveform scrubbers."""
    th = theme or WaveformTheme()
    vol_init = min(1.0, max(0.0, float(default_volume)))

    payloads: list[dict] = []
    cards: list[str] = []

    for idx, tr in enumerate(tracks):
        bars = resample_waveform(tr.waveform_samples, target_bars=bar_count)
        markers_data = [
            {"name": m.name, "start_s": round(m.start_s, 3), "end_s": round(m.end_s, 3)}
            for m in tr.markers
        ]
        payloads.append(
            {
                "id": idx,
                "src": tr.audio_src,
                "duration": round(tr.duration_s, 3),
                "bars": bars,
                "sections": markers_data,
            }
        )

        marker_buttons = [
            (
                f'<button class="sec-btn" data-track="{idx}" data-sec="{m_idx}" '
                f'onclick="seekTrack({idx}, {m.start_s:.3f}, true)">'
                f'{html.escape(m.name)} <span class="ts">{_fmt_time(m.start_s)}</span></button>'
            )
            for m_idx, m in enumerate(tr.markers)
        ]

        notes_html = ""
        toggle_html = ""
        if tr.notes:
            dot_cls = tr.notes_status if tr.notes_status in ("ok", "warn") else "neutral"
            toggle_html = (
                f'<button class="notes-toggle" id="notes-btn-{idx}" '
                f'onclick="toggleNotes({idx})" aria-expanded="false">'
                f'<span class="dot {dot_cls}"></span>{html.escape(tr.notes_label)}</button>'
            )
            items = []
            for item in tr.notes:
                val_cls = f"note-val {item.status}" if item.status in ("ok", "warn") else "note-val"
                items.append(
                    f'<li><span class="note-label">{html.escape(item.label)}</span>'
                    f'<span class="{val_cls}">{html.escape(item.value)}</span></li>'
                )
            notes_html = f'<ul class="notes-list" id="notes-{idx}" hidden>{"".join(items)}</ul>'

        cards.append(
            f"""
            <section class="card" id="card-{idx}">
              <div class="card-head">
                <h2>{html.escape(tr.title)}</h2>
                <span class="time-readout" id="time-{idx}">0:00 / {_fmt_time(tr.duration_s)}</span>
              </div>

              <audio id="audio-{idx}" preload="metadata" src="{html.escape(tr.audio_src)}"></audio>

              <div class="player-row">
                <button class="play-btn" id="play-{idx}" onclick="togglePlay({idx})" aria-label="Play or pause">
                  <span class="icon-play">&#9654;</span>
                  <span class="icon-pause">&#10074;&#10074;</span>
                </button>
                <div class="wave-wrap" id="wave-wrap-{idx}">
                  <canvas class="wave-canvas" id="wave-{idx}" height="108"></canvas>
                  <div class="hover-tip" id="tip-{idx}">0:00</div>
                </div>
                <div class="vol-col" title="Volume">
                  <input
                    class="vol-slider"
                    id="vol-{idx}"
                    type="range"
                    min="0"
                    max="1"
                    step="0.01"
                    value="{vol_init:.2f}"
                    orient="vertical"
                    aria-label="Volume"
                    oninput="setVolume({idx}, this.value)"
                  />
                </div>
              </div>

              <div class="footer-row">
                <div class="sections">{"".join(marker_buttons)}</div>
                {toggle_html}
              </div>
              {notes_html}
            </section>
            """
        )

    tracks_json = json.dumps(payloads)

    return f"""<!doctype html>
<html lang="en">
<head>
  <meta charset="utf-8" />
  <title>{html.escape(page_title)}</title>
  <style>
    :root {{
      --wf-bg: {th.bg};
      --wf-surface: {th.surface};
      --wf-panel: {th.panel};
      --wf-border: {th.border};
      --wf-border-subtle: {th.border_subtle};
      --wf-text: {th.text};
      --wf-muted: {th.muted};
      --wf-subtle: {th.subtle};
      --wf-accent-start: {th.accent_start};
      --wf-accent-end: {th.accent_end};
      --wf-unplayed: {th.unplayed};
      --wf-ok: {th.ok};
      --wf-warn: {th.warn};
      --wf-radius: {th.radius};
      --wf-font: {th.font_family};
    }}
    * {{ box-sizing: border-box; }}
    body {{
      font-family: var(--wf-font);
      background: var(--wf-bg);
      color: var(--wf-text);
      max-width: 900px;
      margin: 2rem auto;
      padding: 0 1.25rem 3rem;
    }}
    header {{ margin-bottom: 1.5rem; }}
    header h1 {{
      margin: 0;
      font-size: 1.3rem;
      font-weight: 600;
      color: var(--wf-text);
      letter-spacing: -0.01em;
    }}
    .card {{
      background: var(--wf-surface);
      border: 1px solid var(--wf-border);
      border-radius: var(--wf-radius);
      padding: 1.15rem 1.25rem;
      margin-bottom: 1.25rem;
      transition: border-color 0.15s ease;
    }}
    .card.playing {{ border-color: var(--wf-accent-start); }}
    .card-head {{
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      gap: 1rem;
      margin-bottom: 0.85rem;
    }}
    .card-head h2 {{ margin: 0; font-size: 1.08rem; font-weight: 600; }}
    .time-readout {{
      font-size: 0.82rem;
      font-variant-numeric: tabular-nums;
      color: var(--wf-muted);
    }}
    .player-row {{ display: flex; align-items: center; gap: 0.85rem; }}
    .play-btn {{
      width: 48px;
      height: 48px;
      flex: 0 0 48px;
      border-radius: 50%;
      border: none;
      background: linear-gradient(135deg, var(--wf-accent-start), var(--wf-accent-end));
      color: var(--wf-panel);
      font-size: 1.05rem;
      cursor: pointer;
      display: flex;
      align-items: center;
      justify-content: center;
      transition: transform 0.12s ease, filter 0.12s ease;
    }}
    .play-btn:hover {{ transform: scale(1.05); filter: brightness(1.08); }}
    .play-btn .icon-play {{ margin-left: 3px; }}
    .play-btn .icon-pause {{ display: none; }}
    .card.playing .play-btn .icon-play {{ display: none; }}
    .card.playing .play-btn .icon-pause {{ display: inline; }}
    .wave-wrap {{
      position: relative;
      flex: 1;
      height: 108px;
      background: var(--wf-panel);
      border: 1px solid var(--wf-border-subtle);
      border-radius: 10px;
      overflow: hidden;
      cursor: pointer;
      user-select: none;
    }}
    .wave-canvas {{ display: block; width: 100%; height: 100%; }}
    .hover-tip {{
      position: absolute;
      top: 6px;
      transform: translateX(-50%);
      background: rgba(15, 23, 42, 0.92);
      color: var(--wf-text);
      border: 1px solid var(--wf-unplayed);
      font-size: 0.72rem;
      padding: 2px 6px;
      border-radius: 5px;
      pointer-events: none;
      opacity: 0;
      transition: opacity 0.1s ease;
    }}
    .vol-col {{
      flex: 0 0 26px;
      height: 108px;
      display: flex;
      align-items: center;
      justify-content: center;
      background: var(--wf-panel);
      border: 1px solid var(--wf-border-subtle);
      border-radius: 8px;
    }}
    .vol-slider {{
      writing-mode: vertical-lr;
      direction: rtl;
      width: 6px;
      height: 88px;
      margin: 0;
      accent-color: var(--wf-accent-start);
      cursor: pointer;
    }}
    .footer-row {{
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 0.75rem;
      margin-top: 0.75rem;
      flex-wrap: wrap;
    }}
    .sections {{ display: flex; gap: 0.4rem; flex-wrap: wrap; }}
    .sec-btn {{
      background: var(--wf-border-subtle);
      color: var(--wf-text);
      border: 1px solid var(--wf-unplayed);
      padding: 0.24rem 0.6rem;
      border-radius: 6px;
      font-size: 0.78rem;
      cursor: pointer;
    }}
    .sec-btn:hover {{ filter: brightness(1.15); }}
    .sec-btn.active {{ border-color: var(--wf-accent-start); }}
    .ts {{ color: var(--wf-subtle); margin-left: 0.25rem; font-variant-numeric: tabular-nums; }}
    .notes-toggle {{
      margin-left: auto;
      font-size: 0.8rem;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      gap: 0.4rem;
      padding: 0.24rem 0.65rem;
      border-radius: 6px;
      background: var(--wf-panel);
      border: 1px solid var(--wf-border-subtle);
      color: var(--wf-muted);
      user-select: none;
    }}
    .notes-toggle:hover, .notes-toggle[aria-expanded="true"] {{
      color: var(--wf-text);
      border-color: var(--wf-unplayed);
    }}
    .notes-list {{
      list-style: none;
      margin: 0.65rem 0 0;
      padding: 0.65rem 0.9rem;
      background: var(--wf-panel);
      border: 1px solid var(--wf-border-subtle);
      border-radius: 8px;
      font-size: 0.82rem;
    }}
    .notes-list[hidden] {{ display: none; }}
    .notes-list li {{
      display: flex;
      justify-content: space-between;
      gap: 1rem;
      padding: 0.34rem 0;
      border-bottom: 1px solid var(--wf-border-subtle);
    }}
    .notes-list li:last-child {{ border-bottom: none; }}
    .note-label {{ color: var(--wf-subtle); }}
    .note-val {{ color: var(--wf-text); text-align: right; }}
    .note-val.ok {{ color: var(--wf-ok); font-weight: 600; }}
    .note-val.warn {{ color: var(--wf-warn); font-weight: 600; }}
    .dot {{ width: 7px; height: 7px; border-radius: 50%; display: inline-block; background: var(--wf-subtle); }}
    .dot.ok {{ background: var(--wf-ok); }}
    .dot.warn {{ background: var(--wf-warn); }}
  </style>
</head>
<body>
  <header><h1>{html.escape(page_title)}</h1></header>
  {"".join(cards)}
  <script>
    const TRACKS = {tracks_json};
    const DEFAULT_VOL = {vol_init:.2f};
    const CSS = getComputedStyle(document.documentElement);
    const C_START = CSS.getPropertyValue("--wf-accent-start").trim() || "#38bdf8";
    const C_END = CSS.getPropertyValue("--wf-accent-end").trim() || "#818cf8";
    const C_UNPLAYED = CSS.getPropertyValue("--wf-unplayed").trim() || "#334155";
    let activeTrackId = 0;
    const hoverFrac = {{}};
    const dragging = {{}};
    const volumes = {{}};

    function fmtTime(sec) {{
      if (!isFinite(sec) || sec < 0) sec = 0;
      const m = Math.floor(sec / 60);
      const s = Math.floor(sec % 60);
      return m + ":" + String(s).padStart(2, "0");
    }}

    function drawWave(id) {{
      const tr = TRACKS[id];
      const canvas = document.getElementById("wave-" + id);
      const wrap = document.getElementById("wave-wrap-" + id);
      const audio = document.getElementById("audio-" + id);
      if (!canvas || !wrap || !audio) return;

      const dpr = window.devicePixelRatio || 1;
      const w = wrap.clientWidth || 680;
      const h = wrap.clientHeight || 108;
      if (canvas.width !== Math.floor(w * dpr) || canvas.height !== Math.floor(h * dpr)) {{
        canvas.width = Math.floor(w * dpr);
        canvas.height = Math.floor(h * dpr);
      }}
      const ctx = canvas.getContext("2d");
      ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
      ctx.clearRect(0, 0, w, h);

      const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : tr.duration;
      const progress = dur > 0 ? Math.min(1, Math.max(0, audio.currentTime / dur)) : 0;
      const playX = progress * w;
      const vol = volumes[id] !== undefined ? volumes[id] : DEFAULT_VOL;

      const midY = h * 0.56;
      ctx.strokeStyle = "rgba(148, 163, 184, 0.14)";
      ctx.lineWidth = 1;
      ctx.beginPath();
      ctx.moveTo(0, midY);
      ctx.lineTo(w, midY);
      ctx.stroke();

      ctx.font = "10px system-ui, sans-serif";
      for (const sec of tr.sections) {{
        const sx = (sec.start_s / Math.max(dur, 1e-6)) * w;
        ctx.strokeStyle = "rgba(148, 163, 184, 0.24)";
        ctx.setLineDash([3, 3]);
        ctx.beginPath();
        ctx.moveTo(sx, 0);
        ctx.lineTo(sx, h);
        ctx.stroke();
        ctx.setLineDash([]);
        ctx.fillStyle = "rgba(148, 163, 184, 0.68)";
        ctx.fillText(sec.name, sx + 5, 13);
      }}

      const bars = tr.bars;
      const count = bars.length;
      const step = w / count;
      const barW = Math.max(1.5, step * 0.68);
      const playedGrad = ctx.createLinearGradient(0, 0, w, 0);
      playedGrad.addColorStop(0, C_START);
      playedGrad.addColorStop(1, C_END);

      const maxUp = midY - 18;
      const maxDown = h - midY - 6;

      for (let i = 0; i < count; i++) {{
        const x = i * step + (step - barW) * 0.5;
        const amp = bars[i] * vol;
        const upH = Math.max(1, amp * maxUp);
        const downH = Math.max(1, amp * maxDown * 0.82);
        const isPlayed = (x + barW * 0.5) <= playX;

        ctx.fillStyle = isPlayed ? playedGrad : C_UNPLAYED;
        ctx.fillRect(x, midY - upH, barW, upH);

        ctx.globalAlpha = 0.45;
        ctx.fillRect(x, midY + 1, barW, downH);
        ctx.globalAlpha = 1.0;
      }}

      if (hoverFrac[id] !== undefined) {{
        const hx = hoverFrac[id] * w;
        ctx.strokeStyle = "rgba(248, 250, 252, 0.35)";
        ctx.lineWidth = 1;
        ctx.beginPath();
        ctx.moveTo(hx, 0);
        ctx.lineTo(hx, h);
        ctx.stroke();
      }}

      ctx.save();
      ctx.shadowColor = C_START;
      ctx.shadowBlur = 8;
      ctx.strokeStyle = "#f8fafc";
      ctx.lineWidth = 2;
      ctx.beginPath();
      ctx.moveTo(playX, 0);
      ctx.lineTo(playX, h);
      ctx.stroke();
      ctx.restore();
    }}

    function syncUI(id) {{
      const tr = TRACKS[id];
      const audio = document.getElementById("audio-" + id);
      const card = document.getElementById("card-" + id);
      const timeEl = document.getElementById("time-" + id);
      if (!audio) return;

      const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : tr.duration;
      const t = audio.currentTime || 0;
      timeEl.textContent = fmtTime(t) + " / " + fmtTime(dur);

      const playing = !audio.paused && !audio.ended;
      card.classList.toggle("playing", playing);

      tr.sections.forEach((sec, sIdx) => {{
        const btn = document.querySelector(`.sec-btn[data-track="${{id}}"][data-sec="${{sIdx}}"]`);
        if (btn) btn.classList.toggle("active", t >= sec.start_s && t < sec.end_s);
      }});
      drawWave(id);
    }}

    function pauseOthers(exceptId) {{
      for (const tr of TRACKS) {{
        if (tr.id !== exceptId) {{
          const other = document.getElementById("audio-" + tr.id);
          if (other && !other.paused) {{
            other.pause();
            syncUI(tr.id);
          }}
        }}
      }}
    }}

    function togglePlay(id) {{
      activeTrackId = id;
      const audio = document.getElementById("audio-" + id);
      if (!audio) return;
      if (audio.paused) {{
        pauseOthers(id);
        audio.play();
      }} else {{
        audio.pause();
      }}
      syncUI(id);
    }}

    function seekTrack(id, seconds, autoPlay) {{
      activeTrackId = id;
      const audio = document.getElementById("audio-" + id);
      if (!audio) return;
      audio.currentTime = Math.max(0, seconds);
      if (autoPlay) {{
        pauseOthers(id);
        audio.play();
      }}
      syncUI(id);
    }}

    function setVolume(id, val) {{
      const v = Math.min(1, Math.max(0, parseFloat(val)));
      volumes[id] = v;
      const audio = document.getElementById("audio-" + id);
      if (audio) audio.volume = v;
      drawWave(id);
    }}

    function toggleNotes(id) {{
      const list = document.getElementById("notes-" + id);
      const btn = document.getElementById("notes-btn-" + id);
      if (!list || !btn) return;
      const opening = list.hidden;
      list.hidden = !opening;
      btn.setAttribute("aria-expanded", opening ? "true" : "false");
    }}

    function scrubFromPointer(id, clientX, autoPlay) {{
      const wrap = document.getElementById("wave-wrap-" + id);
      const audio = document.getElementById("audio-" + id);
      const tr = TRACKS[id];
      const rect = wrap.getBoundingClientRect();
      const frac = Math.min(1, Math.max(0, (clientX - rect.left) / Math.max(rect.width, 1)));
      const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : tr.duration;
      seekTrack(id, frac * dur, autoPlay);
    }}

    for (const tr of TRACKS) {{
      const id = tr.id;
      const wrap = document.getElementById("wave-wrap-" + id);
      const tip = document.getElementById("tip-" + id);
      const audio = document.getElementById("audio-" + id);
      volumes[id] = DEFAULT_VOL;
      audio.volume = DEFAULT_VOL;

      wrap.addEventListener("pointerdown", (e) => {{
        dragging[id] = true;
        wrap.setPointerCapture(e.pointerId);
        scrubFromPointer(id, e.clientX, false);
      }});
      wrap.addEventListener("pointermove", (e) => {{
        const rect = wrap.getBoundingClientRect();
        const frac = Math.min(1, Math.max(0, (e.clientX - rect.left) / Math.max(rect.width, 1)));
        hoverFrac[id] = frac;
        const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : tr.duration;
        tip.textContent = fmtTime(frac * dur);
        tip.style.left = Math.min(rect.width - 24, Math.max(24, frac * rect.width)) + "px";
        tip.style.opacity = "1";
        if (dragging[id]) {{
          scrubFromPointer(id, e.clientX, false);
        }} else {{
          drawWave(id);
        }}
      }});
      wrap.addEventListener("pointerup", (e) => {{
        if (dragging[id]) {{
          dragging[id] = false;
          wrap.releasePointerCapture(e.pointerId);
          scrubFromPointer(id, e.clientX, true);
        }}
      }});
      wrap.addEventListener("pointerleave", () => {{
        hoverFrac[id] = undefined;
        tip.style.opacity = "0";
        drawWave(id);
      }});

      audio.addEventListener("play", () => syncUI(id));
      audio.addEventListener("pause", () => syncUI(id));
      audio.addEventListener("ended", () => syncUI(id));
      audio.addEventListener("loadedmetadata", () => syncUI(id));
      syncUI(id);
    }}

    function animate() {{
      for (const tr of TRACKS) {{
        const audio = document.getElementById("audio-" + tr.id);
        if (audio && !audio.paused && !audio.ended) syncUI(tr.id);
      }}
      requestAnimationFrame(animate);
    }}
    requestAnimationFrame(animate);

    window.addEventListener("resize", () => {{
      for (const tr of TRACKS) drawWave(tr.id);
    }});
    window.addEventListener("keydown", (e) => {{
      if (e.code === "Space" && e.target.tagName !== "INPUT" && e.target.tagName !== "BUTTON") {{
        e.preventDefault();
        togglePlay(activeTrackId);
      }}
    }});
  </script>
</body>
</html>
"""
