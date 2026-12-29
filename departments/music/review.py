"""Music Department Review Bench (thin composition over frontend-waveform-player-python)."""

from __future__ import annotations

from dataclasses import dataclass
from pathlib import Path
import sys
from typing import Sequence

from validate import AudioAudit


def _add_widget(domain: str, widget_id: str) -> None:
    pkg = widget_id.replace("-", "_")
    candidates = [
        Path.cwd() / "cg" / pkg / "src",
        Path.cwd() / "cg" / widget_id / "src",
        Path(__file__).resolve().parents[2] / "Widget_Library" / domain / widget_id / "src",
        Path.home() / ".local" / "share" / "cartograph" / "Widget_Library" / domain / widget_id / "src",
    ]
    for src in candidates:
        if src.is_dir():
            if str(src) not in sys.path:
                sys.path.insert(0, str(src))
            return


_add_widget("frontend", "frontend-waveform-player-python")
_add_widget("frontend", "frontend-playlist-doc-renderer-python")
_add_widget("frontend", "frontend-ensemble-stage-visualizer-python")
_add_widget("frontend", "frontend-album-score-player-python")

from album_score_player import (  # noqa: E402
    AlbumSection,
    AlbumTrack,
    enhance_html_with_score_mode,
)
from ensemble_stage_visualizer import StageTheme, render_stage_widget  # noqa: E402
from playlist_doc_renderer import render_playlist  # noqa: E402
from stage import load_midi_stage_sections  # noqa: E402
from waveform_player import (  # noqa: E402
    NoteItem,
    PlayerMarker,
    PlayerTrack,
    WaveformTheme,
    render_waveform_page,
)

# Warm Obsidian & Brushed Amber palette shared across Score Mode & Studio Bench
DEFAULT_STUDIO_THEME = WaveformTheme(
    bg="#0d0c0a",
    surface="#171512",
    panel="#11100d",
    border="#292520",
    border_subtle="#211e1a",
    text="#f2ece1",
    muted="#9c9284",
    subtle="#6b6256",
    accent_start="#d99b43",
    accent_end="#b87628",
    unplayed="#332e27",
    ok="#6bbf7d",
    warn="#e0a448",
)

DEFAULT_STAGE_THEME = StageTheme(
    bg="#11100d",
    surface="#171512",
    border="#292520",
    arc="rgba(217, 155, 67, 0.14)",
    riser_fill="rgba(41, 35, 28, 0.34)",
    stage_glow="rgba(217, 155, 67, 0.10)",
    text="#f2ece1",
    muted="#9c9284",
)


@dataclass(frozen=True)
class SectionMarker:
    name: str
    start_s: float
    end_s: float
    detail: str = ""


@dataclass(frozen=True)
class ReviewTrack:
    title: str
    concept: str
    preset: str
    audit: AudioAudit
    sections: Sequence[SectionMarker] = ()
    command: str = ""
    midi_path: str | Path | None = None
    loudness_tier: str = ""


def _fmt_time(sec: float) -> str:
    mins = int(max(0.0, sec) // 60)
    rem = int(max(0.0, sec) % 60)
    return f"{mins}:{rem:02d}"


def build_review(
    tracks: Sequence[ReviewTrack],
    out_dir: str | Path,
    title: str = "Music Department",
    midi_path: str | Path | None = None,
    score_mode: bool = True,
    default_mode: str | None = None,
    album_kicker: str = "",
    album_subtitle: str = "",
    cover_image_url: str | None = None,
) -> tuple[Path, Path]:
    """Generate SONGBOOK.md and interactive review.html (Studio Bench + Score Mode)."""
    out_p = Path(out_dir)
    out_p.mkdir(parents=True, exist_ok=True)

    md = render_playlist(
        title=title,
        tracks=[
            {
                "number": idx + 1,
                "title": tr.title,
                "audio_url": tr.audit.wav_path.name,
                "concept": tr.concept,
                "command": tr.command,
            }
            for idx, tr in enumerate(tracks)
        ],
        description="Rendered and audited through the Cartograph Music Department.",
    )
    md_path = out_p / "SONGBOOK.md"
    md_path.write_text(md, encoding="utf-8")

    player_tracks: list[PlayerTrack] = []
    for tr in tracks:
        a = tr.audit
        qa_ok = len(a.violations) == 0
        sr_khz = f"{a.sample_rate / 1000:.1f}".rstrip("0").rstrip(".")
        preset_label = tr.preset.replace("_", " ").title()
        shape_note = (
            "Builds to a central peak, then resolves"
            if a.peaks_in_middle
            else "Steady dynamic contour across movements"
        )
        qa_note = (
            "Clean - no clipping, silence gaps, or harsh jumps"
            if qa_ok
            else f"{len(a.violations)} issue(s) flagged during audio check"
        )
        player_tracks.append(
            PlayerTrack(
                title=tr.title,
                audio_src=a.wav_path.name,
                duration_s=a.duration_s,
                waveform_samples=a.rms_blocks,
                markers=[
                    PlayerMarker(name=s.name, start_s=s.start_s, end_s=s.end_s)
                    for s in tr.sections
                ],
                notes=[
                    NoteItem("Acoustic Space", preset_label),
                    NoteItem("Recording", f"{sr_khz} kHz Stereo, {_fmt_time(a.duration_s)}"),
                    NoteItem("Peak Headroom", f"{a.peak_dbfs:.1f} dBFS"),
                    NoteItem("Dynamic Shape", shape_note),
                    NoteItem("Audio Check", qa_note, status="ok" if qa_ok else "warn"),
                ],
                notes_label="Program Notes",
                notes_status="ok" if qa_ok else "warn",
            )
        )

    page_html = render_waveform_page(
        player_tracks,
        page_title=title,
        theme=DEFAULT_STUDIO_THEME,
        default_volume=1.0,
    )

    # Support per-cue MIDI scores (soundtrack mode) or a single shared midi_path
    sections_by_audio: dict[str, list] = {}
    default_sections = []
    if midi_path is not None and Path(midi_path).is_file():
        default_sections = load_midi_stage_sections(midi_path)
    for idx, tr in enumerate(tracks):
        if tr.midi_path is not None and Path(tr.midi_path).is_file():
            secs = load_midi_stage_sections(tr.midi_path)
            sections_by_audio[f"audio-{idx}"] = secs
            if not default_sections:
                default_sections = secs

    if default_sections or sections_by_audio:
        stage_frag = render_stage_widget(
            sections=default_sections,
            audio_element_ids=[f"audio-{i}" for i in range(len(player_tracks))],
            container_id="cathedral-stage",
            title="Live Performance",
            height_px=340,
            theme=DEFAULT_STAGE_THEME,
            sections_by_audio=sections_by_audio or None,
        )
        marker = "</header>"
        if marker in page_html:
            page_html = page_html.replace(marker, marker + "\n" + stage_frag, 1)

    if score_mode and tracks:
        mode = default_mode if default_mode in ("score", "studio") else ("score" if len(tracks) > 1 else "studio")
        album_tracks = [
            AlbumTrack(
                title=tr.title,
                subtitle="",
                duration_s=tr.audit.duration_s,
                sections=[
                    AlbumSection(name=s.name, start_s=s.start_s, end_s=s.end_s)
                    for s in tr.sections
                ],
            )
            for tr in tracks
        ]
        page_html = enhance_html_with_score_mode(
            page_html=page_html,
            tracks=album_tracks,
            album_kicker=album_kicker,
            album_subtitle=album_subtitle,
            cover_image_url=cover_image_url,
            mode_labels=("Score Mode", "Studio Bench"),
            default_mode=mode,
            default_volume=1.0,
            studio_hide_selectors=(".card", ".esv-card"),
        )

    # Native Score Mode & Studio Bench Repeat / A-B Loop controls (embedded directly in transport row)
    loop_controls_block = """
  <style>
    .asp-loop-left {
      grid-column: 1;
      display: flex;
      align-items: center;
      gap: 6px;
      justify-self: start;
    }
    .asp-repeat-btn {
      position: relative;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      width: 34px;
      height: 34px;
      border-radius: 50%;
      background: transparent;
      border: none;
      color: var(--asp-muted, #9c9284);
      cursor: pointer;
      transition: color 0.14s, background 0.14s;
    }
    .asp-repeat-btn:hover {
      color: var(--asp-text, #f2ece1);
      background: rgba(255, 255, 255, 0.05);
    }
    .asp-repeat-btn.is-active {
      color: var(--asp-accent-start, #d99b43);
    }
    .asp-repeat-btn .asp-repeat-one {
      position: absolute;
      font-size: 9px;
      font-weight: 800;
      line-height: 1;
      top: 50%;
      left: 50%;
      transform: translate(-50%, -48%);
      display: none;
      pointer-events: none;
    }
    .asp-repeat-btn[data-loop="track"] .asp-repeat-one { display: block; }
    .asp-repeat-btn.is-active::after {
      content: "";
      position: absolute;
      bottom: 2px;
      width: 4px;
      height: 4px;
      border-radius: 50%;
      background: var(--asp-accent-start, #d99b43);
    }
    .asp-ab-btn {
      background: transparent;
      border: 1px solid rgba(156, 146, 132, 0.28);
      color: var(--asp-muted, #9c9284);
      border-radius: 999px;
      padding: 3px 9px;
      font-size: 11px;
      font-weight: 600;
      letter-spacing: 0.04em;
      cursor: pointer;
      white-space: nowrap;
      transition: all 0.14s;
    }
    .asp-ab-btn:hover { color: var(--asp-text, #f2ece1); border-color: rgba(242, 236, 225, 0.45); }
    .asp-ab-btn.is-active {
      color: var(--asp-accent-start, #d99b43);
      border-color: var(--asp-accent-start, #d99b43);
      background: rgba(217, 155, 67, 0.14);
    }
    @media (max-width: 520px) {
      .asp-loop-left { grid-column: 1; justify-self: center; }
    }
  </style>
  <script>
    (function() {
      const count = """ + str(len(player_tracks)) + """;
      const audios = [];
      for (let i = 0; i < count; i++) {
        const el = document.getElementById("audio-" + i);
        if (el) audios.push(el);
      }
      let loopMode = "off"; // "off" | "album" | "track"
      let activeAudio = audios[0] || null;
      let abA = null, abB = null;

      function fmt(s) {
        const m = Math.floor(s / 60);
        const r = Math.floor(s % 60);
        return m + ":" + String(r).padStart(2, "0");
      }

      // Build native Repeat SVG icon button + A-B loop pill inside Score Mode's .asp-controls-row
      const repeatSvg =
        '<svg width="18" height="18" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">' +
        '<polyline points="17 1 21 5 17 9"></polyline>' +
        '<path d="M3 11V9a4 4 0 0 1 4-4h14"></path>' +
        '<polyline points="7 23 3 19 7 15"></polyline>' +
        '<path d="M21 13v2a4 4 0 0 1-4 4H3"></path>' +
        '</svg><span class="asp-repeat-one">1</span>';

      const controlsRow = document.querySelector(".asp-controls-row");
      let repeatBtn = null;
      let abBtn = null;

      if (controlsRow) {
        const leftWrap = document.createElement("div");
        leftWrap.className = "asp-loop-left";

        repeatBtn = document.createElement("button");
        repeatBtn.type = "button";
        repeatBtn.className = "asp-repeat-btn";
        repeatBtn.dataset.loop = "off";
        repeatBtn.title = "Repeat: Off (L to cycle: Off → Album → Track)";
        repeatBtn.setAttribute("aria-label", "Repeat mode");
        repeatBtn.innerHTML = repeatSvg;

        abBtn = document.createElement("button");
        abBtn.type = "button";
        abBtn.className = "asp-ab-btn";
        abBtn.title = "A-B Loop: click to set A, click again to set B, third click clears";
        abBtn.textContent = "A–B";

        leftWrap.appendChild(repeatBtn);
        leftWrap.appendChild(abBtn);
        controlsRow.insertBefore(leftWrap, controlsRow.firstChild);
      }

      function applyLoopMode(mode) {
        loopMode = mode;
        audios.forEach(a => { a.loop = (mode === "track"); });
        if (repeatBtn) {
          repeatBtn.dataset.loop = mode;
          repeatBtn.classList.toggle("is-active", mode !== "off");
          const labels = {
            off: "Repeat: Off (click or press L)",
            album: "Repeat: Album (click for Track)",
            track: "Repeat: Single Track (click for Off)"
          };
          repeatBtn.title = labels[mode];
        }
      }

      function updateAbLabel() {
        if (!abBtn) return;
        if (abA === null) {
          abBtn.textContent = "A–B";
          abBtn.classList.remove("is-active");
        } else if (abB === null) {
          abBtn.textContent = "A " + fmt(abA) + " → B?";
          abBtn.classList.add("is-active");
        } else {
          abBtn.textContent = "↻ " + fmt(abA) + "–" + fmt(abB);
          abBtn.classList.add("is-active");
        }
      }

      function cycleLoop() {
        const order = ["off", "album", "track"];
        applyLoopMode(order[(order.indexOf(loopMode) + 1) % order.length]);
      }

      if (repeatBtn) repeatBtn.addEventListener("click", cycleLoop);
      if (abBtn) {
        abBtn.addEventListener("click", () => {
          if (!activeAudio) return;
          if (abA === null) {
            abA = activeAudio.currentTime;
            abB = null;
          } else if (abB === null) {
            const cur = activeAudio.currentTime;
            if (cur > abA + 0.5) {
              abB = cur;
              activeAudio.currentTime = abA;
            } else {
              abA = null;
            }
          } else {
            abA = null;
            abB = null;
          }
          updateAbLabel();
        });
      }

      audios.forEach((cur, i) => {
        cur.addEventListener("play", () => {
          if (activeAudio !== cur) { abA = null; abB = null; updateAbLabel(); }
          activeAudio = cur;
        });
        cur.addEventListener("timeupdate", () => {
          if (cur === activeAudio && abA !== null && abB !== null && cur.currentTime >= abB) {
            cur.currentTime = abA;
          }
        });
        cur.addEventListener("ended", () => {
          if (loopMode === "track") return;
          if (i < count - 1) {
            const nxt = audios[i + 1];
            nxt.currentTime = 0;
            nxt.play();
          } else if (loopMode === "album" && audios.length > 0) {
            audios[0].currentTime = 0;
            audios[0].play();
          }
        });
      });

      document.addEventListener("keydown", (e) => {
        if (e.target && ["INPUT", "TEXTAREA", "SELECT"].includes(e.target.tagName)) return;
        if (e.key === "l" || e.key === "L") cycleLoop();
      });
    })();
  </script>
"""
    page_html = page_html.replace("</body>", loop_controls_block + "</body>", 1)

    html_path = out_p / "review.html"
    html_path.write_text(page_html, encoding="utf-8")
    return md_path, html_path
