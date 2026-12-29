"""Hyper-realistic top-down concert hall ensemble stage visualizer synced to HTML5 audio."""

from __future__ import annotations

from dataclasses import dataclass
import html
import json
from typing import Sequence


@dataclass(frozen=True)
class StageNoteEvent:
    """A single timed note event driving a section's live animation."""

    start_s: float
    end_s: float
    velocity: int = 80
    pitch: int = 60


@dataclass(frozen=True)
class StageSection:
    """An ensemble section placed on the normalized stage (x, y in 0..1)."""

    id: str
    name: str
    x: float
    y: float
    color: str
    radius: float = 0.068
    events: Sequence[StageNoteEvent] = ()
    instrument: str = ""  # piano|harp|cello|strings|pizz|horn|brass|organ|choir|timpani|bells


@dataclass(frozen=True)
class StageTheme:
    """CSS custom property theme tokens for the concert hall stage visualizer."""

    bg: str = "#11100d"
    surface: str = "#171512"
    border: str = "#292520"
    arc: str = "rgba(217, 155, 67, 0.14)"
    riser_fill: str = "rgba(41, 35, 28, 0.34)"
    stage_glow: str = "rgba(217, 155, 67, 0.10)"
    text: str = "#f2ece1"
    muted: str = "#9c9284"
    radius: str = "14px"


def _infer_instrument(name: str, explicit: str = "") -> str:
    if explicit:
        return explicit.lower().strip()
    lower = name.lower()
    if "organ" in lower:
        return "organ"
    if "choir" in lower or "chorus" in lower or "voice" in lower:
        return "choir"
    if "timpani" in lower or "drum" in lower:
        return "timpani"
    if "bell" in lower or "celest" in lower or "chime" in lower:
        return "bells"
    if "piano" in lower:
        return "piano"
    if "harp" in lower:
        return "harp"
    if "guitar" in lower or "nylon" in lower or "acoustic" in lower:
        return "guitar"
    if "horn" in lower:
        return "horn"
    if "brass" in lower or "trumpet" in lower or "trombone" in lower:
        return "brass"
    if "pizz" in lower:
        return "pizz"
    if "cello" in lower or "bass" in lower:
        return "cello"
    if "string" in lower or "violin" in lower or "viola" in lower:
        return "strings"
    return "strings"


def _serialize_sections(sections: Sequence[StageSection]) -> list[dict]:
    return [
        {
            "id": sec.id,
            "name": sec.name,
            "kind": _infer_instrument(sec.name, sec.instrument),
            "x": round(min(0.95, max(0.05, sec.x)), 4),
            "y": round(min(0.90, max(0.10, sec.y)), 4),
            "color": sec.color,
            "radius": round(max(0.03, sec.radius), 4),
            "events": [
                [
                    round(ev.start_s, 3),
                    round(ev.end_s, 3),
                    round(min(1.0, max(0.05, ev.velocity / 127.0)), 3),
                    int(ev.pitch),
                ]
                for ev in sec.events
            ],
        }
        for sec in sections
    ]


def render_stage_widget(
    sections: Sequence[StageSection],
    audio_element_ids: Sequence[str],
    container_id: str = "ensemble-stage",
    title: str = "Live Performance",
    height_px: int = 340,
    theme: StageTheme | None = None,
    sections_by_audio: dict[str, Sequence[StageSection]] | None = None,
) -> str:
    """Return a self-contained HTML/CSS/JS fragment for a detailed concert hall stage.

    Syncs at 60fps to whichever element in *audio_element_ids* is currently playing
    (or was most recently scrubbed/selected). Renders richly shaded instrument
    illustrations (Cremona cello with f-holes & gliding bow, Steinway grand piano
    with active black/white keys, coiled French horn, gilded concert harp, 15-pipe
    cathedral organ facade, hammered copper timpani with striking mallets, choir
    loft with music folders, and chrome chimes).
    """
    if height_px < 120:
        raise ValueError("height_px must be at least 120")
    th = theme or StageTheme()
    safe_id = html.escape(container_id)

    default_payload = _serialize_sections(sections)
    per_audio_payload = (
        {aid: _serialize_sections(secs) for aid, secs in sections_by_audio.items()}
        if sections_by_audio
        else {}
    )

    sections_json = json.dumps(default_payload, separators=(",", ":"))
    per_audio_json = json.dumps(per_audio_payload, separators=(",", ":"))
    audio_ids_json = json.dumps(list(audio_element_ids))

    return f"""
<section class="esv-card" id="{safe_id}-card">
  <style>
    #{safe_id}-card {{
      --esv-bg: {th.bg};
      --esv-surface: {th.surface};
      --esv-border: {th.border};
      --esv-arc: {th.arc};
      --esv-riser-fill: {th.riser_fill};
      --esv-stage-glow: {th.stage_glow};
      --esv-text: {th.text};
      --esv-muted: {th.muted};
      --esv-radius: {th.radius};
      background: var(--esv-surface);
      border: 1px solid var(--esv-border);
      border-radius: var(--esv-radius);
      padding: 1rem 1.2rem 1.1rem;
      margin-bottom: 1.25rem;
    }}
    #{safe_id}-card .esv-head {{
      display: flex;
      justify-content: space-between;
      align-items: baseline;
      margin-bottom: 0.7rem;
    }}
    #{safe_id}-card .esv-head h2 {{
      margin: 0;
      font-size: 1.02rem;
      font-weight: 600;
      color: var(--esv-text);
    }}
    #{safe_id}-card .esv-stage-wrap {{
      position: relative;
      width: 100%;
      height: {int(height_px)}px;
      background: radial-gradient(ellipse at 50% 96%, var(--esv-stage-glow), var(--esv-bg) 74%);
      border: 1px solid var(--esv-border);
      border-radius: 10px;
      overflow: hidden;
    }}
    #{safe_id}-card canvas {{
      display: block;
      width: 100%;
      height: 100%;
    }}
  </style>
  <div class="esv-head">
    <h2>{html.escape(title)}</h2>
  </div>
  <div class="esv-stage-wrap" id="{safe_id}-wrap">
    <canvas id="{safe_id}-canvas" height="{int(height_px)}"></canvas>
  </div>
  <script>
    (function() {{
      const DEFAULT_SECTIONS = {sections_json};
      const SECTIONS_BY_AUDIO = {per_audio_json};
      const AUDIO_IDS = {audio_ids_json};
      const canvas = document.getElementById("{safe_id}-canvas");
      const wrap = document.getElementById("{safe_id}-wrap");
      const card = document.getElementById("{safe_id}-card");
      if (!canvas || !wrap || !card) return;

      const styles = getComputedStyle(card);
      const C_ARC = styles.getPropertyValue("--esv-arc").trim() || "rgba(217, 155, 67, 0.14)";
      const C_RISER = styles.getPropertyValue("--esv-riser-fill").trim() || "rgba(41, 35, 28, 0.34)";
      const C_TEXT = styles.getPropertyValue("--esv-text").trim() || "#f2ece1";
      const C_MUTED = styles.getPropertyValue("--esv-muted").trim() || "#9c9284";

      let lastActiveId = AUDIO_IDS[0] || null;
      let activeKey = "";
      let activeSections = DEFAULT_SECTIONS;
      let smoothLevel = [];
      let lastOnset = [];
      let phase = 0;
      const ripples = [];

      function syncSectionsFor(audioId) {{
        const key = (audioId && SECTIONS_BY_AUDIO[audioId]) ? audioId : "__default__";
        if (key === activeKey) return;
        activeKey = key;
        activeSections = (key === "__default__") ? DEFAULT_SECTIONS : SECTIONS_BY_AUDIO[key];
        smoothLevel = activeSections.map(() => 0);
        lastOnset = activeSections.map(() => -1);
        ripples.length = 0;
      }}
      syncSectionsFor(lastActiveId);

      function getActiveAudio() {{
        for (const id of AUDIO_IDS) {{
          const el = document.getElementById(id);
          if (el && !el.paused && !el.ended) {{
            lastActiveId = id;
            return el;
          }}
        }}
        return lastActiveId ? document.getElementById(lastActiveId) : null;
      }}

      for (const id of AUDIO_IDS) {{
        const el = document.getElementById(id);
        if (el) {{
          el.addEventListener("play", () => {{ lastActiveId = id; }});
          el.addEventListener("seeked", () => {{ lastActiveId = id; }});
        }}
      }}

      function hexToRgba(hex, alpha) {{
        const c = hex.replace("#", "");
        if (c.length !== 6) return `rgba(217, 155, 67, ${{alpha}})`;
        const r = parseInt(c.slice(0, 2), 16);
        const g = parseInt(c.slice(2, 4), 16);
        const b = parseInt(c.slice(4, 6), 16);
        return `rgba(${{r}}, ${{g}}, ${{b}}, ${{alpha}})`;
      }}

      // Illustrated hourglass stringed instrument (Cello or Violin) with varnish,
      // f-holes, ebony fingerboard, bridge, tailpiece, strings, scroll, and bow.
      function drawBowedInstrument(ctx, cx, cy, scale, angleRad, color, lvl, isPizz, t) {{
        ctx.save();
        ctx.translate(cx, cy);
        ctx.rotate(angleRad);
        const s = scale;

        // Soft cast drop shadow
        ctx.fillStyle = "rgba(0, 0, 0, 0.42)";
        ctx.beginPath();
        ctx.ellipse(2, 3, s * 0.56, s * 0.92, 0, 0, Math.PI * 2);
        ctx.fill();

        // Hourglass Cremona spruce/amber body
        const woodGrad = ctx.createRadialGradient(-s * 0.14, -s * 0.15, s * 0.08, 0, s * 0.12, s * 1.05);
        woodGrad.addColorStop(0, lvl > 0.12 ? "#f0ba6a" : "#c9853b");
        woodGrad.addColorStop(0.55, "#8f4b1a");
        woodGrad.addColorStop(1, "#4a220b");

        ctx.beginPath();
        ctx.moveTo(0, -s * 0.72);
        // Right upper bout -> C-bout waist -> lower bout
        ctx.bezierCurveTo(s * 0.42, -s * 0.72, s * 0.48, -s * 0.34, s * 0.25, -s * 0.16);
        ctx.bezierCurveTo(s * 0.17, -s * 0.06, s * 0.17, s * 0.08, s * 0.28, s * 0.18);
        ctx.bezierCurveTo(s * 0.58, s * 0.36, s * 0.56, s * 0.88, 0, s * 0.90);
        // Left lower bout -> C-bout waist -> upper bout
        ctx.bezierCurveTo(-s * 0.56, s * 0.88, -s * 0.58, s * 0.36, -s * 0.28, s * 0.18);
        ctx.bezierCurveTo(-s * 0.17, s * 0.08, -s * 0.17, -s * 0.06, -s * 0.25, -s * 0.16);
        ctx.bezierCurveTo(-s * 0.48, -s * 0.34, -s * 0.42, -s * 0.72, 0, -s * 0.72);
        ctx.closePath();
        ctx.fillStyle = woodGrad;
        ctx.fill();
        ctx.strokeStyle = lvl > 0.15 ? "#f5cf86" : "#b87a3d";
        ctx.lineWidth = 1.1;
        ctx.stroke();

        // Carved f-holes
        ctx.strokeStyle = "rgba(18, 10, 5, 0.88)";
        ctx.lineWidth = Math.max(1.0, s * 0.055);
        ctx.lineCap = "round";
        for (const side of [-1, 1]) {{
          ctx.beginPath();
          ctx.moveTo(side * s * 0.16, -s * 0.02);
          ctx.bezierCurveTo(side * s * 0.23, s * 0.08, side * s * 0.18, s * 0.24, side * s * 0.25, s * 0.34);
          ctx.stroke();
        }}

        // Neck + pegbox + carved scroll
        ctx.fillStyle = "#6e3a16";
        ctx.fillRect(-s * 0.075, -s * 1.24, s * 0.15, s * 0.56);
        ctx.fillStyle = "#181411";
        // Tuning pegs
        ctx.fillRect(-s * 0.19, -s * 1.18, s * 0.38, s * 0.04);
        ctx.fillRect(-s * 0.19, -s * 1.09, s * 0.38, s * 0.04);
        // Scroll volute
        ctx.fillStyle = "#7e441c";
        ctx.beginPath();
        ctx.arc(0, -s * 1.29, s * 0.095, 0, Math.PI * 2);
        ctx.fill();

        // Ebony fingerboard
        ctx.fillStyle = "#171412";
        ctx.beginPath();
        ctx.moveTo(-s * 0.065, -s * 1.06);
        ctx.lineTo(s * 0.065, -s * 1.06);
        ctx.lineTo(s * 0.095, s * 0.06);
        ctx.lineTo(-s * 0.095, s * 0.06);
        ctx.closePath();
        ctx.fill();

        // Maple bridge
        ctx.fillStyle = "#e8cb99";
        ctx.fillRect(-s * 0.14, s * 0.20, s * 0.28, s * 0.055);

        // Ebony tailpiece
        ctx.fillStyle = "#161311";
        ctx.beginPath();
        ctx.moveTo(-s * 0.09, s * 0.42);
        ctx.lineTo(s * 0.09, s * 0.42);
        ctx.lineTo(s * 0.05, s * 0.84);
        ctx.lineTo(-s * 0.05, s * 0.84);
        ctx.closePath();
        ctx.fill();

        // 4 metallic silver-wound strings
        ctx.strokeStyle = lvl > 0.15 ? "rgba(250, 240, 220, 0.92)" : "rgba(215, 200, 178, 0.55)";
        ctx.lineWidth = 0.65;
        for (let i = 0; i < 4; i++) {{
          const f = (i - 1.5) * 0.035 * s;
          const vib = (lvl > 0.08 && !isPizz) ? Math.sin(t * 42 + i * 2.1) * 0.8 * lvl : 0;
          ctx.beginPath();
          ctx.moveTo(f * 0.65, -s * 1.05);
          ctx.quadraticCurveTo(f + vib, s * 0.12, f * 0.85, s * 0.44);
          ctx.stroke();
        }}

        // Pernambuco bow with ivory horsehair gliding across the strings
        if (!isPizz) {{
          const bowSlide = Math.sin(t * 5.8 + cx * 0.02) * (s * 0.46) * (0.15 + lvl * 0.85);
          const by = s * 0.13;
          ctx.save();
          ctx.translate(bowSlide, by);
          ctx.rotate(-0.08 + lvl * 0.06);
          // Horsehair ribbon
          ctx.strokeStyle = "rgba(245, 238, 224, 0.85)";
          ctx.lineWidth = 1.25;
          ctx.beginPath();
          ctx.moveTo(-s * 0.88, 1.5);
          ctx.lineTo(s * 0.88, 1.5);
          ctx.stroke();
          // Pernambuco stick
          ctx.strokeStyle = "#8a3c19";
          ctx.lineWidth = 1.8;
          ctx.beginPath();
          ctx.moveTo(-s * 0.90, -1.0);
          ctx.lineTo(s * 0.90, -0.2);
          ctx.stroke();
          // Ebony frog
          ctx.fillStyle = "#161311";
          ctx.fillRect(-s * 0.86, -1.5, s * 0.16, 4);
          ctx.restore();
        }} else if (lvl > 0.1) {{
          // Crisp pizzicato finger glint
          ctx.strokeStyle = hexToRgba(color, 0.85 * lvl);
          ctx.lineWidth = 1.3;
          ctx.beginPath();
          ctx.arc(0, s * 0.08, s * (0.24 + lvl * 0.35), 0, Math.PI * 2);
          ctx.stroke();
        }}
        ctx.restore();
      }}

      // Illustrated Steinway Concert Grand Piano
      function drawPiano(ctx, sx, sy, r, color, lvl, pitches) {{
        ctx.save();
        ctx.translate(sx, sy);
        // Drop shadow
        ctx.fillStyle = "rgba(0, 0, 0, 0.45)";
        ctx.beginPath();
        ctx.ellipse(3, 5, r * 1.1, r * 0.85, 0, 0, Math.PI * 2);
        ctx.fill();

        // Glossy ebony lacquer body
        const lidGrad = ctx.createLinearGradient(-r, -r, r, r);
        lidGrad.addColorStop(0, "#2c2824");
        lidGrad.addColorStop(0.45, "#151311");
        lidGrad.addColorStop(1, "#090807");
        ctx.beginPath();
        ctx.moveTo(-r * 1.05, r * 0.56);
        ctx.lineTo(-r * 1.05, -r * 0.66);
        ctx.bezierCurveTo(-r * 1.05, -r * 1.24, r * 0.25, -r * 1.24, r * 0.50, -r * 0.48);
        ctx.bezierCurveTo(r * 0.68, 0.04, r * 1.05, -r * 0.04, r * 1.05, r * 0.56);
        ctx.closePath();
        ctx.fillStyle = lidGrad;
        ctx.fill();
        ctx.strokeStyle = lvl > 0.15 ? "#d99b43" : "#4a4137";
        ctx.lineWidth = 1.6;
        ctx.stroke();

        // Cast-iron gold harp plate inside open rim
        const plateGrad = ctx.createLinearGradient(-r * 0.8, -r * 0.7, r * 0.5, r * 0.2);
        plateGrad.addColorStop(0, hexToRgba("#d99b43", 0.34 + lvl * 0.35));
        plateGrad.addColorStop(1, hexToRgba("#8a5a18", 0.20 + lvl * 0.25));
        ctx.beginPath();
        ctx.moveTo(-r * 0.88, r * 0.20);
        ctx.lineTo(-r * 0.88, -r * 0.55);
        ctx.bezierCurveTo(-r * 0.88, -r * 1.0, r * 0.15, -r * 1.0, r * 0.36, -r * 0.38);
        ctx.bezierCurveTo(r * 0.50, 0.02, r * 0.85, 0.0, r * 0.85, r * 0.20);
        ctx.closePath();
        ctx.fillStyle = plateGrad;
        ctx.fill();

        // Diagonal copper bass & steel treble strings
        ctx.strokeStyle = hexToRgba("#f2d08b", 0.32 + lvl * 0.52);
        ctx.lineWidth = 0.8;
        for (let i = -4; i <= 4; i++) {{
          ctx.beginPath();
          ctx.moveTo(i * r * 0.18, r * 0.18);
          ctx.lineTo(i * r * 0.14 - r * 0.22, -r * 0.62 + Math.abs(i) * r * 0.05);
          ctx.stroke();
        }}

        // Red felt damper rail
        ctx.fillStyle = "#6e1d1b";
        ctx.fillRect(-r * 0.92, r * 0.19, r * 1.84, r * 0.07);

        // Realistic white + black octave keyboard
        const kw = r * 1.92;
        const kh = r * 0.34;
        const kx = -kw * 0.5;
        const ky = r * 0.26;
        ctx.fillStyle = "#efe8da";
        ctx.fillRect(kx, ky, kw, kh);

        const whiteCount = 14;
        const ww = kw / whiteCount;
        ctx.strokeStyle = "rgba(20, 16, 12, 0.35)";
        ctx.lineWidth = 0.7;
        for (let i = 1; i < whiteCount; i++) {{
          ctx.beginPath();
          ctx.moveTo(kx + i * ww, ky);
          ctx.lineTo(kx + i * ww, ky + kh);
          ctx.stroke();
        }}
        // Active keys glow warm amber
        for (const p of pitches) {{
          const frac = Math.min(0.96, Math.max(0, (p - 36) / 60));
          ctx.fillStyle = "#d99b43";
          ctx.fillRect(kx + frac * (kw - ww), ky, ww, kh);
        }}
        // Black accidentals
        const blackPattern = [1, 1, 0, 1, 1, 1, 0];
        ctx.fillStyle = "#161311";
        for (let i = 0; i < whiteCount - 1; i++) {{
          if (blackPattern[i % 7]) {{
            ctx.fillRect(kx + (i + 0.68) * ww, ky, ww * 0.64, kh * 0.58);
          }}
        }}
        ctx.restore();
      }}

      // Illustrated Cathedral Pipe Organ Facade (15 cylindrical shaded pipes + oak case)
      function drawOrgan(ctx, sx, sy, r, color, lvl, pitches) {{
        ctx.save();
        ctx.translate(sx, sy);
        const count = 15;
        const totalW = r * 3.4;
        const step = totalW / count;

        // Dark carved oak organ case backing
        ctx.fillStyle = "#221a13";
        ctx.strokeStyle = "#5c4630";
        ctx.lineWidth = 1.4;
        ctx.fillRect(-totalW * 0.54, -r * 0.85, totalW * 1.08, r * 1.45);
        ctx.strokeRect(-totalW * 0.54, -r * 0.85, totalW * 1.08, r * 1.45);

        for (let i = 0; i < count; i++) {{
          // Symmetrical 3-tower cathedral pipe profile
          const centerDist = Math.abs(i - 7) / 7;
          const towerBoost = (i === 0 || i === 1 || i === 13 || i === 14) ? 0.25 : 0;
          const ph = r * (0.62 + (1 - centerDist) * 0.68 + towerBoost);
          const px = -totalW * 0.5 + i * step + step * 0.14;
          const pw = step * 0.72;
          const py = r * 0.44 - ph;

          let lit = lvl * 0.35;
          for (const p of pitches) {{
            const idx = Math.round(((p - 36) / 48) * (count - 1));
            if (Math.abs(idx - i) <= 1) lit = Math.max(lit, 0.95);
          }}

          // Cylindrical metallic brass/pewter pipe gradient
          const pg = ctx.createLinearGradient(px, py, px + pw, py);
          pg.addColorStop(0, lit > 0.6 ? "#9e6b22" : "#52463a");
          pg.addColorStop(0.42, lit > 0.6 ? "#fce09c" : "#b8aa96");
          pg.addColorStop(1, lit > 0.6 ? "#6e4714" : "#3a322a");
          ctx.fillStyle = pg;
          ctx.fillRect(px, py, pw, ph);

          // Pipe mouth (labium) notch near bottom
          ctx.fillStyle = "#17120e";
          ctx.beginPath();
          ctx.moveTo(px + pw * 0.18, r * 0.34);
          ctx.lineTo(px + pw * 0.82, r * 0.34);
          ctx.lineTo(px + pw * 0.5, r * 0.24);
          ctx.closePath();
          ctx.fill();
        }}

        // Cornice & base oak rail
        ctx.fillStyle = "#3a2a1d";
        ctx.fillRect(-totalW * 0.56, r * 0.42, totalW * 1.12, r * 0.20);
        ctx.strokeStyle = hexToRgba("#d99b43", 0.45 + lvl * 0.45);
        ctx.lineWidth = 1.2;
        ctx.strokeRect(-totalW * 0.56, r * 0.42, totalW * 1.12, r * 0.20);
        ctx.restore();
      }}

      // Illustrated Coiled French Horn or Brass Section
      function drawBrassOrHorn(ctx, sx, sy, r, color, lvl, isHorn) {{
        ctx.save();
        ctx.translate(sx, sy);

        if (lvl > 0.05) {{
          const coneGrad = ctx.createLinearGradient(0, 0, 0, r * 2.1);
          coneGrad.addColorStop(0, hexToRgba("#f2c66d", 0.34 * lvl));
          coneGrad.addColorStop(1, hexToRgba("#d99b43", 0.0));
          ctx.fillStyle = coneGrad;
          ctx.beginPath();
          ctx.moveTo(-r * 0.45, r * 0.2);
          ctx.lineTo(-r * 1.15, r * 2.0);
          ctx.lineTo(r * 1.15, r * 2.0);
          ctx.lineTo(r * 0.45, r * 0.2);
          ctx.closePath();
          ctx.fill();
        }}

        const brassGrad = ctx.createLinearGradient(-r, -r, r, r);
        brassGrad.addColorStop(0, "#fae09e");
        brassGrad.addColorStop(0.5, "#d49435");
        brassGrad.addColorStop(1, "#784912");

        if (isHorn) {{
          // Coiled double French Horn tubing
          ctx.strokeStyle = brassGrad;
          ctx.lineWidth = Math.max(2.6, r * 0.14);
          ctx.beginPath();
          ctx.arc(0, -r * 0.05, r * 0.56, 0, Math.PI * 2);
          ctx.stroke();
          ctx.lineWidth = Math.max(1.8, r * 0.09);
          ctx.beginPath();
          ctx.arc(0, -r * 0.05, r * 0.36, 0, Math.PI * 2);
          ctx.stroke();
          // 3 rotary valves in the center
          for (let i = -1; i <= 1; i++) {{
            ctx.fillStyle = "#e8bc6b";
            ctx.beginPath();
            ctx.arc(i * r * 0.16, -r * 0.05, r * 0.07, 0, Math.PI * 2);
            ctx.fill();
          }}
          // Wide flared bell on lower right
          ctx.beginPath();
          ctx.moveTo(r * 0.34, r * 0.32);
          ctx.quadraticCurveTo(r * 0.65, r * 0.42, r * 0.92, r * 0.62);
          ctx.lineTo(r * 0.56, r * 0.86);
          ctx.quadraticCurveTo(r * 0.44, r * 0.58, r * 0.22, r * 0.46);
          ctx.closePath();
          ctx.fillStyle = brassGrad;
          ctx.fill();
          // Dark bell throat
          ctx.fillStyle = lvl > 0.2 ? "#fce09c" : "#24170a";
          ctx.beginPath();
          ctx.ellipse(r * 0.74, r * 0.74, r * 0.22, r * 0.11, -0.65, 0, Math.PI * 2);
          ctx.fill();
        }} else {{
          // Pair of orchestral trumpets/trombones angled forward
          for (const side of [-1, 1]) {{
            ctx.save();
            ctx.translate(side * r * 0.46, 0);
            ctx.rotate(side * -0.18);
            // Main tubing + slide loop
            ctx.strokeStyle = brassGrad;
            ctx.lineWidth = Math.max(2.0, r * 0.11);
            ctx.beginPath();
            ctx.moveTo(0, -r * 0.68);
            ctx.lineTo(0, r * 0.52);
            ctx.stroke();
            ctx.strokeRect(-r * 0.14, -r * 0.38, r * 0.28, r * 0.52);
            // Flared brass bell
            ctx.beginPath();
            ctx.moveTo(-r * 0.06, r * 0.34);
            ctx.lineTo(r * 0.06, r * 0.34);
            ctx.lineTo(r * 0.28, r * 0.78);
            ctx.lineTo(-r * 0.28, r * 0.78);
            ctx.closePath();
            ctx.fillStyle = brassGrad;
            ctx.fill();
            // Bell interior
            ctx.fillStyle = lvl > 0.2 ? "#fce09c" : "#24170a";
            ctx.beginPath();
            ctx.ellipse(0, r * 0.78, r * 0.25, r * 0.08, 0, 0, Math.PI * 2);
            ctx.fill();
            ctx.restore();
          }}
        }}
        ctx.restore();
      }}

      // Illustrated Gilded Concert Grand Harp
      function drawHarp(ctx, sx, sy, r, color, lvl, pitches, t) {{
        ctx.save();
        ctx.translate(sx, sy);
        const goldGrad = ctx.createLinearGradient(-r, -r, r, r);
        goldGrad.addColorStop(0, "#fce4a8");
        goldGrad.addColorStop(0.5, "#d69a3f");
        goldGrad.addColorStop(1, "#7d5116");

        // Soundbox body (tapered spruce)
        ctx.beginPath();
        ctx.moveTo(r * 0.66, -r * 0.34);
        ctx.lineTo(r * 0.16, r * 0.78);
        ctx.lineTo(-r * 0.12, r * 0.78);
        ctx.lineTo(r * 0.46, -r * 0.34);
        ctx.closePath();
        ctx.fillStyle = "#8a4d1e";
        ctx.fill();
        ctx.strokeStyle = goldGrad;
        ctx.lineWidth = 1.2;
        ctx.stroke();

        // 11 taut concert harp strings (red C / dark F color-coded!)
        for (let i = 0; i < 11; i++) {{
          const frac = i / 10;
          const xTop = -r * 0.46 + frac * r * 0.94;
          const yTop = -r * 0.68 + Math.sin(frac * Math.PI) * r * 0.22 + frac * r * 0.30;
          const xBot = -r * 0.44 + frac * r * 0.56;
          const yBot = r * 0.64 - frac * r * 0.34;
          const vib = lvl > 0.06 ? Math.sin(t * 34 + i * 1.9) * 1.8 * lvl : 0;
          ctx.strokeStyle = (i % 7 === 0) ? "#d95b43" : (i % 7 === 3 ? "#6b7c93" : (lvl > 0.15 ? "#f7f1e6" : "rgba(235, 222, 196, 0.55)"));
          ctx.lineWidth = 0.85;
          ctx.beginPath();
          ctx.moveTo(xTop, yTop);
          ctx.quadraticCurveTo((xTop + xBot) * 0.5 + vib, (yTop + yBot) * 0.5, xBot, yBot);
          ctx.stroke();
        }}

        // Fluted gilded pillar + S-curved neck + crown
        ctx.strokeStyle = goldGrad;
        ctx.lineWidth = Math.max(3.0, r * 0.15);
        ctx.lineCap = "round";
        ctx.beginPath();
        ctx.moveTo(-r * 0.58, r * 0.78);
        ctx.lineTo(-r * 0.58, -r * 0.76);
        ctx.stroke();
        ctx.lineWidth = Math.max(2.4, r * 0.12);
        ctx.beginPath();
        ctx.moveTo(-r * 0.58, -r * 0.76);
        ctx.bezierCurveTo(-r * 0.12, -r * 0.96, r * 0.26, -r * 0.24, r * 0.62, -r * 0.36);
        ctx.stroke();
        // Pedestal base
        ctx.fillStyle = goldGrad;
        ctx.fillRect(-r * 0.72, r * 0.74, r * 0.94, r * 0.14);
        ctx.restore();
      }}

      // Illustrated Concert Choir Loft (robed singers holding open cream music folders)
      function drawChoir(ctx, sx, sy, r, color, lvl) {{
        ctx.save();
        ctx.translate(sx, sy);
        for (let row = 0; row < 2; row++) {{
          const count = row === 0 ? 5 : 6;
          const ry = (row - 0.5) * r * 0.56;
          for (let i = 0; i < count; i++) {{
            const frac = (i / (count - 1)) - 0.5;
            const ox = frac * r * (1.75 + row * 0.28);
            const oy = ry + Math.abs(frac) * r * 0.24;
            // Robed shoulders
            ctx.fillStyle = lvl > 0.15 ? "#382c22" : "#221c17";
            ctx.strokeStyle = hexToRgba(color, 0.45 + lvl * 0.45);
            ctx.lineWidth = 1.0;
            ctx.beginPath();
            ctx.ellipse(ox, oy + r * 0.08, r * 0.18, r * 0.11, 0, 0, Math.PI * 2);
            ctx.fill();
            ctx.stroke();
            // Head
            ctx.fillStyle = hexToRgba("#e8d6be", 0.55 + lvl * 0.40);
            ctx.beginPath();
            ctx.arc(ox, oy - r * 0.06, r * 0.095, 0, Math.PI * 2);
            ctx.fill();
            // Open sheet-music folder catching stage light
            ctx.fillStyle = lvl > 0.15 ? "#f5ecd8" : "#9c907f";
            ctx.fillRect(ox - r * 0.11, oy + r * 0.08, r * 0.22, r * 0.08);
          }}
        }}
        ctx.restore();
      }}

      // Illustrated Hammered Copper Timpani Kettledrums with Striking Mallets
      function drawTimpani(ctx, sx, sy, r, color, lvl, t) {{
        ctx.save();
        ctx.translate(sx, sy);
        const drums = [
          [-r * 0.80, r * 0.16, r * 0.34],
          [-r * 0.28, -r * 0.28, r * 0.40],
          [r * 0.30, -r * 0.26, r * 0.37],
          [r * 0.80, r * 0.16, r * 0.31],
        ];
        for (const [dx, dy, dr] of drums) {{
          // Hammered copper bowl rim
          const copGrad = ctx.createRadialGradient(dx - dr * 0.3, dy - dr * 0.3, dr * 0.1, dx, dy, dr);
          copGrad.addColorStop(0, "#f2b279");
          copGrad.addColorStop(0.65, "#b86430");
          copGrad.addColorStop(1, "#5c2a12");
          ctx.fillStyle = copGrad;
          ctx.beginPath();
          ctx.arc(dx, dy, dr, 0, Math.PI * 2);
          ctx.fill();

          // Taut calfskin drumhead
          const headGrad = ctx.createRadialGradient(dx, dy, dr * 0.05, dx, dy, dr * 0.78);
          headGrad.addColorStop(0, lvl > 0.18 ? "#faf2e1" : "#ded2bc");
          headGrad.addColorStop(1, "#a6957c");
          ctx.fillStyle = headGrad;
          ctx.beginPath();
          ctx.arc(dx, dy, dr * 0.78, 0, Math.PI * 2);
          ctx.fill();

          // 6 chrome tension lugs around rim
          ctx.fillStyle = "#e2dcd0";
          for (let k = 0; k < 6; k++) {{
            const a = (k / 6) * Math.PI * 2;
            ctx.beginPath();
            ctx.arc(dx + Math.cos(a) * dr * 0.90, dy + Math.sin(a) * dr * 0.90, 1.5, 0, Math.PI * 2);
            ctx.fill();
          }}
        }}
        // Pair of felt-tipped bamboo mallets bouncing on strikes
        const strike = lvl > 0.12 ? Math.abs(Math.sin(t * 14)) * r * 0.22 * lvl : 0;
        for (const side of [-1, 1]) {{
          ctx.strokeStyle = "#c9a66b";
          ctx.lineWidth = 1.6;
          ctx.beginPath();
          ctx.moveTo(side * r * 0.36, r * 0.74);
          ctx.lineTo(side * r * 0.24, r * 0.06 - strike);
          ctx.stroke();
          ctx.fillStyle = "#f7f1e6";
          ctx.beginPath();
          ctx.arc(side * r * 0.24, r * 0.06 - strike, r * 0.09, 0, Math.PI * 2);
          ctx.fill();
        }}
        ctx.restore();
      }}

      // Illustrated Orchestral Tubular Chimes / Celesta Rack
      function drawBells(ctx, sx, sy, r, color, lvl, pitches) {{
        ctx.save();
        ctx.translate(sx, sy);
        const tubes = 9;
        const w = r * 1.65;
        const step = w / tubes;
        // Brushed dark brass stand frame
        ctx.strokeStyle = "#8a6834";
        ctx.lineWidth = 2.2;
        ctx.strokeRect(-w * 0.56, -r * 0.62, w * 1.12, r * 1.32);

        for (let i = 0; i < tubes; i++) {{
          const tx = -w * 0.45 + i * step;
          const th = r * (1.12 - i * 0.075);
          let lit = lvl * 0.4;
          for (const p of pitches) {{
            if (p % tubes === i) lit = 1.0;
          }}
          const tg = ctx.createLinearGradient(tx - 1.5, 0, tx + 1.5, 0);
          tg.addColorStop(0, lit > 0.7 ? "#d99b43" : "#6b6458");
          tg.addColorStop(0.5, lit > 0.7 ? "#fff8e8" : "#d9d0be");
          tg.addColorStop(1, lit > 0.7 ? "#8c5c19" : "#4a443b");
          ctx.strokeStyle = tg;
          ctx.lineWidth = 2.8;
          ctx.beginPath();
          ctx.moveTo(tx, -r * 0.56);
          ctx.lineTo(tx, -r * 0.56 + th);
          ctx.stroke();
        }}
        ctx.restore();
      }}

      // Illustrated Spanish Classical Nylon Guitar with spruce top, mosaic rosette,
      // rosewood tie-block bridge, ebony fingerboard with frets, slotted headstock,
      // and 6 individually vibrating nylon/wound strings.
      function drawGuitar(ctx, sx, sy, r, color, lvl, pitches, t) {{
        ctx.save();
        ctx.translate(sx, sy);
        ctx.rotate(-0.36);
        const s = r * 1.05;

        // Soft cast drop shadow
        ctx.fillStyle = "rgba(0, 0, 0, 0.44)";
        ctx.beginPath();
        ctx.ellipse(3, 5, s * 0.68, s * 1.02, 0, 0, Math.PI * 2);
        ctx.fill();

        // Classical figure-8 cedar/spruce body
        const bodyGrad = ctx.createRadialGradient(-s * 0.14, s * 0.12, s * 0.08, 0, s * 0.25, s * 1.15);
        bodyGrad.addColorStop(0, lvl > 0.12 ? "#f4cc82" : "#dba65c");
        bodyGrad.addColorStop(0.55, "#b06a29");
        bodyGrad.addColorStop(1, "#5c2e10");

        ctx.beginPath();
        ctx.moveTo(0, -s * 0.44);
        // Right upper bout -> waist -> wide lower bout
        ctx.bezierCurveTo(s * 0.46, -s * 0.44, s * 0.54, -s * 0.08, s * 0.30, s * 0.08);
        ctx.bezierCurveTo(s * 0.24, s * 0.14, s * 0.26, s * 0.24, s * 0.40, s * 0.34);
        ctx.bezierCurveTo(s * 0.68, s * 0.54, s * 0.64, s * 1.04, 0, s * 1.05);
        // Left lower bout -> waist -> upper bout
        ctx.bezierCurveTo(-s * 0.64, s * 1.04, -s * 0.68, s * 0.54, -s * 0.40, s * 0.34);
        ctx.bezierCurveTo(-s * 0.26, s * 0.24, -s * 0.24, s * 0.14, -s * 0.30, s * 0.08);
        ctx.bezierCurveTo(-s * 0.54, -s * 0.08, -s * 0.46, -s * 0.44, 0, -s * 0.44);
        ctx.closePath();
        ctx.fillStyle = bodyGrad;
        ctx.fill();
        ctx.strokeStyle = lvl > 0.14 ? "#f7dda4" : "#c78c48";
        ctx.lineWidth = 1.6;
        ctx.stroke();

        // Dark circular soundhole + inlaid mosaic rosette
        const holeY = s * 0.10;
        const holeR = s * 0.21;
        ctx.strokeStyle = "#e8c47a";
        ctx.lineWidth = Math.max(1.4, s * 0.045);
        ctx.beginPath();
        ctx.arc(0, holeY, holeR * 1.24, 0, Math.PI * 2);
        ctx.stroke();
        ctx.strokeStyle = "#3b1d0b";
        ctx.lineWidth = Math.max(1.0, s * 0.025);
        ctx.beginPath();
        ctx.arc(0, holeY, holeR * 1.12, 0, Math.PI * 2);
        ctx.stroke();
        ctx.fillStyle = "#120c08";
        ctx.beginPath();
        ctx.arc(0, holeY, holeR, 0, Math.PI * 2);
        ctx.fill();

        // Rosewood tie-block bridge + ivory saddle
        ctx.fillStyle = "#2b1509";
        ctx.fillRect(-s * 0.30, s * 0.56, s * 0.60, s * 0.13);
        ctx.fillStyle = "#f2e8d5";
        ctx.fillRect(-s * 0.18, s * 0.59, s * 0.36, s * 0.032);

        // Ebony neck & fingerboard extending upward
        const neckW = s * 0.20;
        ctx.fillStyle = "#1c1512";
        ctx.fillRect(-neckW * 0.5, -s * 1.22, neckW, s * 1.12);
        // Ivory nut
        ctx.fillStyle = "#f2e8d5";
        ctx.fillRect(-neckW * 0.5, -s * 1.22, neckW, s * 0.03);
        // Silver fret wires
        ctx.strokeStyle = "rgba(225, 215, 198, 0.55)";
        ctx.lineWidth = 0.9;
        for (let f = 1; f <= 10; f++) {{
          const fy = -s * 1.20 + f * (s * 0.105);
          ctx.beginPath();
          ctx.moveTo(-neckW * 0.48, fy);
          ctx.lineTo(neckW * 0.48, fy);
          ctx.stroke();
        }}

        // Slotted classical headstock + 6 pearl tuning pegs
        ctx.fillStyle = "#4d2710";
        ctx.fillRect(-s * 0.15, -s * 1.56, s * 0.30, s * 0.34);
        ctx.fillStyle = "#140e0b";
        ctx.fillRect(-s * 0.09, -s * 1.50, s * 0.055, s * 0.22);
        ctx.fillRect(s * 0.035, -s * 1.50, s * 0.055, s * 0.22);
        ctx.fillStyle = "#f0e6d2";
        for (let k = 0; k < 3; k++) {{
          const py = -s * 1.48 + k * (s * 0.09);
          ctx.beginPath();
          ctx.arc(-s * 0.20, py, s * 0.032, 0, Math.PI * 2);
          ctx.arc(s * 0.20, py, s * 0.032, 0, Math.PI * 2);
          ctx.fill();
        }}

        // 6 individual strings (bass wound -> treble nylon) with live pluck shimmer
        const openPitches = [40, 45, 50, 55, 59, 64];
        for (let i = 0; i < 6; i++) {{
          const frac = (i - 2.5) / 5.0;
          const xTop = frac * neckW * 0.80;
          const xBot = frac * s * 0.28;
          let active = false;
          for (const p of pitches) {{
            const lo = openPitches[i];
            const hi = i < 5 ? openPitches[i + 1] + 2 : 84;
            if (p >= lo && p <= hi) {{
              active = true;
              break;
            }}
          }}
          const vib = active ? Math.sin(t * (28 + i * 5)) * 1.5 * Math.max(0.4, lvl) : 0;
          ctx.strokeStyle = active
            ? "#fff3cc"
            : (i < 3 ? "rgba(218, 180, 118, 0.78)" : "rgba(240, 234, 222, 0.65)");
          ctx.lineWidth = active ? 1.5 : (i < 3 ? 1.0 : 0.75);
          ctx.beginPath();
          ctx.moveTo(xTop, -s * 1.22);
          ctx.quadraticCurveTo((xTop + xBot) * 0.5 + vib, holeY, xBot, s * 0.60);
          ctx.stroke();
        }}
        ctx.restore();
      }}

      function drawStage() {{
        const dpr = window.devicePixelRatio || 1;
        const w = wrap.clientWidth || 760;
        const h = wrap.clientHeight || {int(height_px)};
        if (canvas.width !== Math.floor(w * dpr) || canvas.height !== Math.floor(h * dpr)) {{
          canvas.width = Math.floor(w * dpr);
          canvas.height = Math.floor(h * dpr);
        }}
        const ctx = canvas.getContext("2d");
        ctx.setTransform(dpr, 0, 0, dpr, 0, 0);
        ctx.clearRect(0, 0, w, h);

        const audio = getActiveAudio();
        syncSectionsFor(audio ? audio.id : lastActiveId);
        const t = audio ? (audio.currentTime || 0) : 0;
        const isPlaying = !!(audio && !audio.paused && !audio.ended);
        if (isPlaying) phase += 0.08;

        // Tiered concert hall stage risers centered on the conductor podium
        const cx = w * 0.5;
        const cy = h * 0.96;
        const maxR = Math.min(w * 0.49, h * 0.92);
        const tiers = [1.0, 0.78, 0.54, 0.30];
        for (let i = 0; i < tiers.length; i++) {{
          const rad = maxR * tiers[i];
          ctx.beginPath();
          ctx.arc(cx, cy, rad, Math.PI * 1.02, Math.PI * 1.98);
          ctx.lineTo(cx, cy);
          ctx.closePath();
          ctx.fillStyle = i % 2 === 0 ? C_RISER : "rgba(0, 0, 0, 0.14)";
          ctx.fill();
          ctx.strokeStyle = C_ARC;
          ctx.lineWidth = i === 0 ? 1.4 : 1.0;
          ctx.beginPath();
          ctx.arc(cx, cy, rad, Math.PI * 1.02, Math.PI * 1.98);
          ctx.stroke();
        }}

        // Conductor podium + animated baton
        ctx.fillStyle = "rgba(217, 155, 67, 0.22)";
        ctx.strokeStyle = C_ARC;
        ctx.lineWidth = 1.2;
        ctx.fillRect(cx - 18, cy - 16, 36, 12);
        ctx.strokeRect(cx - 18, cy - 16, 36, 12);
        if (isPlaying) {{
          const bx = cx + Math.sin(phase) * 11;
          const by = cy - 18 - Math.abs(Math.cos(phase)) * 7;
          ctx.strokeStyle = C_TEXT;
          ctx.lineWidth = 1.4;
          ctx.beginPath();
          ctx.moveTo(cx, cy - 11);
          ctx.lineTo(bx, by);
          ctx.stroke();
        }}

        // Acoustic ripples
        for (let rIdx = ripples.length - 1; rIdx >= 0; rIdx--) {{
          const rp = ripples[rIdx];
          rp.age += 0.025;
          if (rp.age >= 1.0) {{
            ripples.splice(rIdx, 1);
            continue;
          }}
          const rad = rp.baseR + rp.age * (rp.baseR * 1.55);
          ctx.strokeStyle = hexToRgba(rp.color, (1.0 - rp.age) * 0.34 * rp.vel);
          ctx.lineWidth = 1.3;
          ctx.beginPath();
          ctx.arc(rp.x, rp.y, rad, 0, Math.PI * 2);
          ctx.stroke();
        }}

        const minDim = Math.min(w, h);
        activeSections.forEach((sec, idx) => {{
          let maxVel = 0;
          let count = 0;
          let newestStart = -1;
          const activePitches = [];

          for (const ev of sec.events) {{
            if (ev[0] <= t && t <= ev[1]) {{
              count += 1;
              if (ev[2] > maxVel) maxVel = ev[2];
              if (ev[0] > newestStart) newestStart = ev[0];
              if (activePitches.length < 10) activePitches.push(ev[3]);
            }}
          }}

          const target = count > 0 ? Math.min(1.0, maxVel * (0.75 + Math.min(count, 5) * 0.06)) : 0;
          smoothLevel[idx] += (target - smoothLevel[idx]) * (target > smoothLevel[idx] ? 0.35 : 0.14);
          const lvl = smoothLevel[idx];

          const sx = sec.x * w;
          const sy = sec.y * h;
          const baseR = Math.max(19, sec.radius * minDim);

          if (isPlaying && newestStart >= 0 && Math.abs(newestStart - lastOnset[idx]) > 0.07) {{
            lastOnset[idx] = newestStart;
            if (ripples.length < 48) {{
              ripples.push({{ x: sx, y: sy, baseR: baseR * 0.9, color: sec.color, vel: maxVel, age: 0 }});
            }}
          }}

          // Warm stage spotlight wash when section is active
          if (lvl > 0.03) {{
            const grad = ctx.createRadialGradient(sx, sy, baseR * 0.15, sx, sy, baseR * 2.25);
            grad.addColorStop(0, hexToRgba(sec.color, 0.34 * lvl));
            grad.addColorStop(1, hexToRgba(sec.color, 0.0));
            ctx.fillStyle = grad;
            ctx.beginPath();
            ctx.arc(sx, sy, baseR * 2.25, 0, Math.PI * 2);
            ctx.fill();
          }}

          // Render hyper-realistic instrument illustration
          const kind = sec.kind || "strings";
          if (kind === "piano") {{
            drawPiano(ctx, sx, sy, baseR, sec.color, lvl, activePitches);
          }} else if (kind === "organ") {{
            drawOrgan(ctx, sx, sy, baseR, sec.color, lvl, activePitches);
          }} else if (kind === "harp") {{
            drawHarp(ctx, sx, sy, baseR, sec.color, lvl, activePitches, t);
          }} else if (kind === "guitar") {{
            drawGuitar(ctx, sx, sy, baseR * 1.15, sec.color, lvl, activePitches, t);
          }} else if (kind === "horn" || kind === "brass") {{
            drawBrassOrHorn(ctx, sx, sy, baseR, sec.color, lvl, kind === "horn");
          }} else if (kind === "choir") {{
            drawChoir(ctx, sx, sy, baseR, sec.color, lvl);
          }} else if (kind === "timpani") {{
            drawTimpani(ctx, sx, sy, baseR, sec.color, lvl, t);
          }} else if (kind === "bells") {{
            drawBells(ctx, sx, sy, baseR, sec.color, lvl, activePitches);
          }} else if (kind === "cello") {{
            drawBowedInstrument(ctx, sx, sy, baseR * 0.95, 0.14, sec.color, lvl, false, t);
          }} else {{
            // Violin/viola ensemble: 3 detailed angled instruments in a section arc
            const isPizz = kind === "pizz";
            for (let k = -1; k <= 1; k++) {{
              drawBowedInstrument(
                ctx,
                sx + k * baseR * 0.72,
                sy + Math.abs(k) * baseR * 0.22,
                baseR * 0.56,
                k * 0.18,
                sec.color,
                lvl,
                isPizz,
                t + k * 0.25
              );
            }}
          }}

          // Section label
          ctx.font = (lvl > 0.2 ? "600 " : "500 ") + "11px system-ui, sans-serif";
          ctx.textAlign = "center";
          ctx.fillStyle = lvl > 0.15 ? C_TEXT : C_MUTED;
          ctx.fillText(sec.name, sx, sy + baseR * 1.15 + 14);
        }});

        requestAnimationFrame(drawStage);
      }}

      requestAnimationFrame(drawStage);
    }})();
  </script>
</section>
"""
