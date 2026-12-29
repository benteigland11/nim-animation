"""Self-contained streaming-style centered album score player HTML/CSS/JS renderer.

Provides both:
  - ``render_score_player_assets(...)`` for embedding a centered, self-contained
    album player card into an existing HTML audio review page (hiding studio and
    visualizer elements when in Score Mode), and
  - ``enhance_html_with_score_mode(...)`` to inject a Score Mode / Studio Bench
    switcher and the centered player card with crisp inline SVG transport and
    volume/mute icons.
"""

from __future__ import annotations

from dataclasses import dataclass
import html
import json
from typing import Sequence


@dataclass(frozen=True)
class AlbumSection:
    """A named section or movement inside an album track."""

    name: str
    start_s: float
    end_s: float


@dataclass(frozen=True)
class AlbumTrack:
    """Metadata for a single track in the album score player."""

    title: str
    subtitle: str = ""
    duration_s: float = 0.0
    audio_element_id: str = ""
    sections: Sequence[AlbumSection] = ()


@dataclass(frozen=True)
class ScorePlayerTheme:
    """CSS custom property theme tokens for the album score player."""

    bg: str = "#0d0c0a"
    surface: str = "#171512"
    surface_alt: str = "#11100d"
    border: str = "#292520"
    border_subtle: str = "#211e1a"
    text: str = "#f2ece1"
    muted: str = "#9c9284"
    subtle: str = "#6b6256"
    accent_start: str = "#d99b43"
    accent_end: str = "#b87628"
    accent_fg: str = "#120f0b"
    unplayed: str = "#332e27"
    hover_bg: str = "rgba(217, 155, 67, 0.08)"
    active_bg: str = "rgba(217, 155, 67, 0.14)"
    active_border: str = "rgba(217, 155, 67, 0.30)"
    card_shadow: str = "0 24px 60px rgba(0, 0, 0, 0.65), 0 0 0 1px rgba(242, 236, 225, 0.05)"
    thumb_color: str = "#f7f1e6"
    thumb_glow: str = "rgba(217, 155, 67, 0.55)"
    cover_bg_start: str = "#1f1b16"
    cover_bg_end: str = "#12100d"
    cover_glow_a: str = "rgba(217, 155, 67, 0.18)"
    cover_glow_b: str = "rgba(184, 118, 40, 0.12)"
    cover_play_glow: str = "rgba(217, 155, 67, 0.18)"
    cover_radius: str = "16px"
    cover_size: str = "220px"
    radius: str = "22px"
    row_radius: str = "10px"
    card_max_width: str = "460px"
    font_family: str = "system-ui, -apple-system, sans-serif"


@dataclass(frozen=True)
class ScorePlayerAssets:
    """Rendered HTML/CSS/JS pieces for embedding the album score player."""

    styles_html: str
    switcher_html: str
    body_html: str
    script_html: str


@dataclass(frozen=True)
class ScorePlayerIcons:
    """Overridable inline SVG icon markup for transport and volume controls."""

    play: str = (
        '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true">'
        '<path d="M8 5.14v13.72a1 1 0 0 0 1.52.85l11.02-6.86a1 1 0 0 0 0-1.7L9.52 4.29A1 1 0 0 0 8 5.14z"/>'
        "</svg>"
    )
    pause: str = (
        '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true">'
        '<rect x="6" y="4" width="4.5" height="16" rx="1.2"/>'
        '<rect x="13.5" y="4" width="4.5" height="16" rx="1.2"/>'
        "</svg>"
    )
    prev_track: str = (
        '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true">'
        '<rect x="5" y="5" width="2.2" height="14" rx="1"/>'
        '<path d="M18.2 5.4a1 1 0 0 1 1.5.86v11.48a1 1 0 0 1-1.5.86L9.1 12.86a1 1 0 0 1 0-1.72l9.1-5.74z"/>'
        "</svg>"
    )
    next_track: str = (
        '<svg viewBox="0 0 24 24" width="18" height="18" fill="currentColor" aria-hidden="true">'
        '<rect x="16.8" y="5" width="2.2" height="14" rx="1"/>'
        '<path d="M5.8 5.4a1 1 0 0 0-1.5.86v11.48a1 1 0 0 0 1.5.86l9.1-5.74a1 1 0 0 0 0-1.72L5.8 5.4z"/>'
        "</svg>"
    )
    vol_high: str = (
        '<svg class="asp-ico-vol-high" viewBox="0 0 24 24" width="18" height="18" fill="none" '
        'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" fill="currentColor" stroke="none"/>'
        '<path d="M15.54 8.46a5 5 0 0 1 0 7.07"/>'
        '<path d="M19.07 4.93a10 10 0 0 1 0 14.14"/>'
        "</svg>"
    )
    vol_low: str = (
        '<svg class="asp-ico-vol-low" viewBox="0 0 24 24" width="18" height="18" fill="none" '
        'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" fill="currentColor" stroke="none"/>'
        '<path d="M15.54 8.46a5 5 0 0 1 0 7.07"/>'
        "</svg>"
    )
    vol_mute: str = (
        '<svg class="asp-ico-vol-mute" viewBox="0 0 24 24" width="18" height="18" fill="none" '
        'stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<polygon points="11 5 6 9 2 9 2 15 6 15 11 19 11 5" fill="currentColor" stroke="none"/>'
        '<line x1="22" y1="9" x2="16" y2="15"/>'
        '<line x1="16" y1="9" x2="22" y2="15"/>'
        "</svg>"
    )
    cover_placeholder: str = (
        '<svg class="asp-cover-svg" viewBox="0 0 120 120" width="92" height="92" fill="none" '
        'stroke="currentColor" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">'
        '<circle cx="60" cy="60" r="46" opacity="0.22"/>'
        '<circle cx="60" cy="60" r="32" opacity="0.16"/>'
        '<path d="M52 76V44l26-6v32" stroke-width="2.4"/>'
        '<circle cx="46" cy="76" r="6" fill="currentColor" stroke="none"/>'
        '<circle cx="72" cy="70" r="6" fill="currentColor" stroke="none"/>'
        "</svg>"
    )


def format_duration(seconds: float) -> str:
    """Format a duration in seconds as M:SS."""
    clamped = max(0.0, float(seconds))
    mins = int(clamped // 60)
    secs = int(clamped % 60)
    return f"{mins}:{secs:02d}"


def strip_numeric_prefix(title: str) -> str:
    """Remove a leading numeric track prefix such as '01 - ' for clean display."""
    if " - " in title:
        prefix, rest = title.split(" - ", 1)
        if prefix.strip().isdigit():
            return rest.strip()
    return title


def render_score_player_assets(
    tracks: Sequence[AlbumTrack],
    album_kicker: str = "",
    album_subtitle: str = "",
    cover_image_url: str | None = None,
    mode_labels: tuple[str, str] = ("Score Mode", "Studio Bench"),
    default_mode: str = "score",
    default_volume: float = 1.0,
    show_active_section: bool = False,
    storage_key: str = "album_score_player_mode",
    studio_hide_selectors: Sequence[str] = (".card", ".esv-card"),
    theme: ScorePlayerTheme | None = None,
    icons: ScorePlayerIcons | None = None,
) -> ScorePlayerAssets:
    """Build CSS, mode switcher, centered album player card HTML, and controller JS."""
    if default_mode not in ("score", "studio"):
        raise ValueError("default_mode must be 'score' or 'studio'")

    th = theme or ScorePlayerTheme()
    ic = icons or ScorePlayerIcons()
    vol_init = min(1.0, max(0.0, float(default_volume)))
    total_s = sum(max(0.0, t.duration_s) for t in tracks)
    total_fmt = format_duration(total_s)

    payload: list[dict] = []
    rows: list[str] = []
    for idx, tr in enumerate(tracks):
        clean_title = strip_numeric_prefix(tr.title)
        audio_id = tr.audio_element_id or f"audio-{idx}"
        payload.append(
            {
                "id": idx,
                "audioId": audio_id,
                "title": clean_title,
                "fullTitle": tr.title,
                "subtitle": tr.subtitle,
                "duration": round(max(0.0, tr.duration_s), 3),
                "sections": [
                    {"name": s.name, "start_s": round(s.start_s, 3), "end_s": round(s.end_s, 3)}
                    for s in tr.sections
                ],
            }
        )
        sub_html = f'<span class="asp-sub">{html.escape(tr.subtitle)}</span>' if tr.subtitle else ""
        rows.append(
            f"""
            <button class="asp-row" id="asp-row-{idx}" data-track="{idx}" onclick="aspPlayTrack({idx})">
              <span class="asp-num">
                <span class="asp-idx">{idx + 1}</span>
                <span class="asp-eq" aria-hidden="true"><i></i><i></i><i></i></span>
                <span class="asp-row-play" aria-hidden="true">{ic.play}</span>
              </span>
              <span class="asp-meta">
                <span class="asp-title">{html.escape(clean_title)}</span>
                {sub_html}
              </span>
              <span class="asp-dur">{format_duration(tr.duration_s)}</span>
            </button>
            """
        )

    hide_rules = ",\n    ".join(f"body.asp-mode-score {sel}" for sel in studio_hide_selectors)
    if not hide_rules:
        hide_rules = "body.asp-mode-score .card"

    first_title = payload[0]["title"] if payload else ""
    first_sub = payload[0]["subtitle"] if payload else ""
    first_dur = format_duration(payload[0]["duration"]) if payload else "0:00"
    score_label, studio_label = mode_labels

    styles_html = f"""
  <style id="asp-styles">
    :root {{
      --asp-bg: {th.bg};
      --asp-surface: {th.surface};
      --asp-surface-alt: {th.surface_alt};
      --asp-border: {th.border};
      --asp-border-subtle: {th.border_subtle};
      --asp-text: {th.text};
      --asp-muted: {th.muted};
      --asp-subtle: {th.subtle};
      --asp-accent-start: {th.accent_start};
      --asp-accent-end: {th.accent_end};
      --asp-accent-fg: {th.accent_fg};
      --asp-unplayed: {th.unplayed};
      --asp-hover-bg: {th.hover_bg};
      --asp-active-bg: {th.active_bg};
      --asp-active-border: {th.active_border};
      --asp-card-shadow: {th.card_shadow};
      --asp-thumb-color: {th.thumb_color};
      --asp-thumb-glow: {th.thumb_glow};
      --asp-cover-bg-start: {th.cover_bg_start};
      --asp-cover-bg-end: {th.cover_bg_end};
      --asp-cover-glow-a: {th.cover_glow_a};
      --asp-cover-glow-b: {th.cover_glow_b};
      --asp-cover-play-glow: {th.cover_play_glow};
      --asp-cover-radius: {th.cover_radius};
      --asp-cover-size: {th.cover_size};
      --asp-radius: {th.radius};
      --asp-row-radius: {th.row_radius};
      --asp-card-max-width: {th.card_max_width};
      --asp-font: {th.font_family};
    }}
    header {{
      display: flex;
      align-items: center;
      justify-content: space-between;
      gap: 1rem;
      flex-wrap: wrap;
      margin-bottom: 1.35rem;
    }}
    body.asp-mode-score {{
      min-height: calc(100vh - 4rem);
      display: flex;
      flex-direction: column;
    }}
    .asp-mode-switch {{
      display: inline-flex;
      background: var(--asp-surface);
      border: 1px solid var(--asp-border);
      border-radius: 999px;
      padding: 3px;
      gap: 2px;
    }}
    .asp-mode-btn {{
      border: none;
      background: transparent;
      color: var(--asp-muted);
      font-family: var(--asp-font);
      font-size: 0.78rem;
      font-weight: 600;
      padding: 0.36rem 0.9rem;
      border-radius: 999px;
      cursor: pointer;
      transition: background 0.16s ease, color 0.16s ease;
    }}
    .asp-mode-btn:hover {{ color: var(--asp-text); }}
    .asp-mode-btn.active {{
      background: linear-gradient(135deg, var(--asp-accent-start), var(--asp-accent-end));
      color: var(--asp-accent-fg);
    }}

    /* Mode visibility: Score Mode shows only the centered player card */
    {hide_rules} {{ display: none !important; }}
    body.asp-mode-studio #asp-stage {{ display: none; }}

    /* Centered viewport stage for the Score Card */
    #asp-stage {{
      flex: 1;
      display: flex;
      align-items: center;
      justify-content: center;
      padding: 1rem 0 2rem;
    }}
    #asp-shell {{
      width: 100%;
      max-width: var(--asp-card-max-width);
      background: linear-gradient(165deg, var(--asp-surface), var(--asp-surface-alt));
      border: 1px solid var(--asp-border);
      border-radius: var(--asp-radius);
      box-shadow: var(--asp-card-shadow);
      padding: 1.5rem 1.45rem 1.15rem;
      display: flex;
      flex-direction: column;
      gap: 1.1rem;
    }}

    /* Top hero inside the centered card */
    .asp-hero {{
      display: flex;
      flex-direction: column;
      align-items: center;
      text-align: center;
      gap: 0.32rem;
    }}
    .asp-cover {{
      width: var(--asp-cover-size);
      height: var(--asp-cover-size);
      aspect-ratio: 1 / 1;
      border-radius: var(--asp-cover-radius);
      background:
        radial-gradient(circle at 28% 24%, var(--asp-cover-glow-a), transparent 58%),
        radial-gradient(circle at 76% 80%, var(--asp-cover-glow-b), transparent 55%),
        linear-gradient(145deg, var(--asp-cover-bg-start), var(--asp-cover-bg-end));
      border: 1px solid var(--asp-border);
      box-shadow: 0 14px 32px rgba(0, 0, 0, 0.55);
      display: flex;
      align-items: center;
      justify-content: center;
      overflow: hidden;
      margin-bottom: 0.55rem;
      color: var(--asp-accent-start);
      transition: transform 0.28s ease, box-shadow 0.28s ease;
    }}
    #asp-shell.playing .asp-cover {{
      box-shadow: 0 18px 40px rgba(0, 0, 0, 0.65), 0 0 28px var(--asp-cover-play-glow);
    }}
    .asp-cover-img {{
      width: 100%;
      height: 100%;
      object-fit: cover;
      display: block;
    }}
    .asp-cover-svg {{
      opacity: 0.85;
    }}
    .asp-kicker {{
      font-size: 0.68rem;
      text-transform: uppercase;
      letter-spacing: 0.14em;
      color: var(--asp-accent-start);
      font-weight: 700;
    }}
    .asp-now-title {{
      font-size: 1.32rem;
      font-weight: 700;
      color: var(--asp-text);
      letter-spacing: -0.015em;
      line-height: 1.25;
      max-width: 100%;
    }}
    .asp-now-sec {{
      font-size: 0.84rem;
      color: var(--asp-muted);
      max-width: 100%;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }}
    .asp-now-sec:empty {{ display: none; }}
    #asp-shell.playing .asp-now-sec {{
      color: var(--asp-accent-start);
    }}

    /* Scrubbable timeline inside the card */
    .asp-scrub-block {{
      display: flex;
      flex-direction: column;
      gap: 0.28rem;
    }}
    .asp-prog-track {{
      position: relative;
      width: 100%;
      height: 18px;
      display: flex;
      align-items: center;
      cursor: pointer;
      user-select: none;
    }}
    .asp-prog-bg {{
      width: 100%;
      height: 5px;
      border-radius: 999px;
      background: var(--asp-unplayed);
      overflow: hidden;
    }}
    .asp-prog-fill {{
      height: 100%;
      width: 0%;
      border-radius: 999px;
      background: linear-gradient(90deg, var(--asp-accent-start), var(--asp-accent-end));
    }}
    .asp-prog-thumb {{
      position: absolute;
      left: 0%;
      width: 13px;
      height: 13px;
      border-radius: 50%;
      background: var(--asp-thumb-color);
      box-shadow: 0 0 10px var(--asp-thumb-glow);
      transform: translateX(-50%) scale(0.85);
      opacity: 0;
      transition: opacity 0.12s ease, transform 0.12s ease;
      pointer-events: none;
    }}
    .asp-prog-track:hover .asp-prog-thumb,
    .asp-prog-track.dragging .asp-prog-thumb {{
      opacity: 1;
      transform: translateX(-50%) scale(1);
    }}
    .asp-times {{
      display: flex;
      justify-content: space-between;
      font-size: 0.74rem;
      font-variant-numeric: tabular-nums;
      color: var(--asp-muted);
    }}

    /* Centered transport + volume row */
    .asp-controls-row {{
      display: grid;
      grid-template-columns: 1fr auto 1fr;
      align-items: center;
      gap: 0.5rem;
    }}
    .asp-controls {{
      grid-column: 2;
      display: flex;
      align-items: center;
      justify-content: center;
      gap: 0.9rem;
    }}
    .asp-icon-btn {{
      background: transparent;
      border: none;
      color: var(--asp-muted);
      width: 36px;
      height: 36px;
      border-radius: 50%;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      transition: color 0.12s ease, background 0.12s ease;
    }}
    .asp-icon-btn:hover {{ color: var(--asp-text); background: var(--asp-hover-bg); }}
    .asp-main-play {{
      width: 52px;
      height: 52px;
      border-radius: 50%;
      border: none;
      background: linear-gradient(135deg, var(--asp-accent-start), var(--asp-accent-end));
      color: var(--asp-accent-fg);
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      transition: transform 0.12s ease, filter 0.12s ease;
    }}
    .asp-main-play:hover {{ transform: scale(1.06); filter: brightness(1.08); }}
    .asp-main-play .asp-p-play {{ display: inline-flex; margin-left: 2px; }}
    .asp-main-play .asp-p-pause {{ display: none; }}
    #asp-shell.playing .asp-main-play .asp-p-play {{ display: none; }}
    #asp-shell.playing .asp-main-play .asp-p-pause {{ display: inline-flex; }}

    .asp-vol {{
      grid-column: 3;
      display: flex;
      align-items: center;
      justify-content: flex-end;
      gap: 0.35rem;
    }}
    .asp-mute-btn {{
      background: transparent;
      border: none;
      color: var(--asp-muted);
      width: 30px;
      height: 30px;
      border-radius: 50%;
      cursor: pointer;
      display: inline-flex;
      align-items: center;
      justify-content: center;
      transition: color 0.12s ease, background 0.12s ease;
    }}
    .asp-mute-btn:hover {{ color: var(--asp-text); background: var(--asp-hover-bg); }}
    .asp-mute-btn svg {{ display: none; }}
    .asp-mute-btn[data-vol="high"] .asp-ico-vol-high {{ display: block; }}
    .asp-mute-btn[data-vol="low"] .asp-ico-vol-low {{ display: block; }}
    .asp-mute-btn[data-vol="mute"] .asp-ico-vol-mute {{ display: block; }}
    .asp-vol input[type="range"] {{
      width: 68px;
      accent-color: var(--asp-accent-start);
      cursor: pointer;
    }}

    /* Compact tracklist inside the bottom of the card */
    .asp-divider {{
      height: 1px;
      background: var(--asp-border-subtle);
      margin: 0.1rem 0;
    }}
    .asp-list-head {{
      display: flex;
      justify-content: space-between;
      align-items: center;
      font-size: 0.72rem;
      color: var(--asp-subtle);
      padding: 0 0.4rem;
    }}
    .asp-list {{ display: flex; flex-direction: column; gap: 0.2rem; }}
    .asp-row {{
      width: 100%;
      display: grid;
      grid-template-columns: 28px 1fr auto;
      align-items: center;
      gap: 0.7rem;
      text-align: left;
      background: transparent;
      border: 1px solid transparent;
      border-radius: var(--asp-row-radius);
      padding: 0.58rem 0.6rem;
      color: var(--asp-text);
      font-family: var(--asp-font);
      cursor: pointer;
      transition: background 0.14s ease, border-color 0.14s ease;
    }}
    .asp-row:hover {{ background: var(--asp-hover-bg); }}
    .asp-row.active {{
      background: var(--asp-active-bg);
      border-color: var(--asp-active-border);
    }}
    .asp-num {{
      display: flex;
      align-items: center;
      justify-content: center;
      font-size: 0.82rem;
      font-variant-numeric: tabular-nums;
      color: var(--asp-subtle);
      height: 18px;
    }}
    .asp-row-play {{ display: none; color: var(--asp-text); align-items: center; }}
    .asp-row-play svg {{ width: 14px; height: 14px; }}
    .asp-eq {{ display: none; align-items: flex-end; gap: 2px; height: 13px; }}
    .asp-eq i {{
      display: block;
      width: 2.5px;
      border-radius: 2px;
      background: var(--asp-accent-start);
      animation: aspBounce 0.9s ease-in-out infinite;
    }}
    .asp-eq i:nth-child(1) {{ height: 6px; animation-delay: 0s; }}
    .asp-eq i:nth-child(2) {{ height: 12px; animation-delay: 0.22s; }}
    .asp-eq i:nth-child(3) {{ height: 8px; animation-delay: 0.44s; }}
    @keyframes aspBounce {{
      0%, 100% {{ transform: scaleY(0.45); }}
      50% {{ transform: scaleY(1.0); }}
    }}
    .asp-row:hover .asp-idx {{ display: none; }}
    .asp-row:hover .asp-row-play {{ display: inline-flex; }}
    .asp-row.active.playing .asp-idx,
    .asp-row.active.playing .asp-row-play {{ display: none; }}
    .asp-row.active.playing .asp-eq {{ display: inline-flex; }}
    .asp-row.active .asp-title {{ color: var(--asp-accent-start); }}

    .asp-meta {{ display: flex; flex-direction: column; gap: 0.12rem; min-width: 0; }}
    .asp-title {{
      font-size: 0.9rem;
      font-weight: 600;
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }}
    .asp-sub {{
      font-size: 0.74rem;
      color: var(--asp-muted);
      white-space: nowrap;
      overflow: hidden;
      text-overflow: ellipsis;
    }}
    .asp-dur {{
      font-size: 0.78rem;
      font-variant-numeric: tabular-nums;
      color: var(--asp-muted);
    }}

    @media (max-width: 520px) {{
      .asp-controls-row {{ grid-template-columns: 1fr; gap: 0.75rem; }}
      .asp-controls {{ grid-column: 1; }}
      .asp-vol {{ grid-column: 1; justify-content: center; }}
    }}
  </style>
"""

    switcher_html = f"""
    <div class="asp-mode-switch" role="tablist" aria-label="Player mode">
      <button class="asp-mode-btn" id="asp-mode-score" role="tab" onclick="aspSetMode('score')">{html.escape(score_label)}</button>
      <button class="asp-mode-btn" id="asp-mode-studio" role="tab" onclick="aspSetMode('studio')">{html.escape(studio_label)}</button>
    </div>
"""

    cover_alt = album_subtitle or first_title or "Album cover"
    cover_inner = (
        f'<img class="asp-cover-img" src="{html.escape(cover_image_url)}" alt="{html.escape(cover_alt)}" />'
        if cover_image_url
        else ic.cover_placeholder
    )
    kicker_html = f'<span class="asp-kicker">{html.escape(album_kicker)}</span>' if album_kicker else ""
    list_head_html = (
        f'<div class="asp-list-head"><span>{html.escape(album_subtitle)}</span>'
        f"<span>{len(payload)} tracks &middot; {total_fmt}</span></div>"
        if album_subtitle
        else ""
    )

    body_html = f"""
  <main id="asp-stage" aria-label="Album Score Player">
    <section id="asp-shell">
      <div class="asp-hero">
        <div class="asp-cover" aria-hidden="true">{cover_inner}</div>
        {kicker_html}
        <span class="asp-now-title" id="asp-now-title">{html.escape(first_title)}</span>
        <span class="asp-now-sec" id="asp-now-sec">{html.escape(first_sub)}</span>
      </div>

      <div class="asp-scrub-block">
        <div class="asp-prog-track" id="asp-prog-track">
          <div class="asp-prog-bg"><div class="asp-prog-fill" id="asp-prog-fill"></div></div>
          <div class="asp-prog-thumb" id="asp-prog-thumb"></div>
        </div>
        <div class="asp-times">
          <span id="asp-cur-time">0:00</span>
          <span id="asp-tot-time">{first_dur}</span>
        </div>
      </div>

      <div class="asp-controls-row">
        <div class="asp-controls">
          <button class="asp-icon-btn" onclick="aspPrev()" title="Previous track (P)" aria-label="Previous track">{ic.prev_track}</button>
          <button class="asp-main-play" onclick="aspToggleCurrent()" title="Play or pause (Space)" aria-label="Play or pause">
            <span class="asp-p-play">{ic.play}</span>
            <span class="asp-p-pause">{ic.pause}</span>
          </button>
          <button class="asp-icon-btn" onclick="aspNext()" title="Next track (N)" aria-label="Next track">{ic.next_track}</button>
        </div>
        <div class="asp-vol" title="Volume">
          <button class="asp-mute-btn" id="asp-mute-btn" data-vol="high" onclick="aspToggleMute()" title="Mute or unmute (M)" aria-label="Toggle mute">
            {ic.vol_high}{ic.vol_low}{ic.vol_mute}
          </button>
          <input id="asp-master-vol" type="range" min="0" max="1" step="0.01" value="{vol_init:.2f}" oninput="aspSetMasterVol(this.value)" aria-label="Master volume" />
        </div>
      </div>

      <div class="asp-divider"></div>
      {list_head_html}
      <div class="asp-list">
        {"".join(rows)}
      </div>
    </section>
  </main>
"""

    script_html = f"""
  <script id="asp-script">
    (function() {{
      const ASP_TRACKS = {json.dumps(payload)};
      const ASP_DEFAULT_MODE = {json.dumps(default_mode)};
      const ASP_STORAGE_KEY = {json.dumps(storage_key)};
      const ASP_SHOW_SECTION = {json.dumps(bool(show_active_section))};
      let aspCurrentId = 0;
      let aspDragging = false;
      let aspMasterVol = {vol_init:.2f};
      let aspLastNonZeroVol = {max(0.2, vol_init):.2f};

      function fmt(sec) {{
        if (!isFinite(sec) || sec < 0) sec = 0;
        const m = Math.floor(sec / 60);
        const s = Math.floor(sec % 60);
        return m + ":" + String(s).padStart(2, "0");
      }}

      function getAudio(id) {{
        const item = ASP_TRACKS[id];
        return item ? document.getElementById(item.audioId) : null;
      }}

      function getCurrentId() {{
        if (typeof activeTrackId === "number") return activeTrackId;
        return aspCurrentId;
      }}

      function setCurrentId(id) {{
        aspCurrentId = id;
        if (typeof activeTrackId === "number") activeTrackId = id;
      }}

      function pauseOthers(exceptId) {{
        for (const item of ASP_TRACKS) {{
          if (item.id !== exceptId) {{
            const other = document.getElementById(item.audioId);
            if (other && !other.paused) other.pause();
          }}
        }}
      }}

      function updateVolIcon(v) {{
        const btn = document.getElementById("asp-mute-btn");
        if (!btn) return;
        const state = v <= 0.001 ? "mute" : (v < 0.5 ? "low" : "high");
        btn.setAttribute("data-vol", state);
      }}

      window.aspSetMode = function(mode) {{
        const m = mode === "studio" ? "studio" : "score";
        document.body.classList.toggle("asp-mode-score", m === "score");
        document.body.classList.toggle("asp-mode-studio", m === "studio");
        const bScore = document.getElementById("asp-mode-score");
        const bStudio = document.getElementById("asp-mode-studio");
        if (bScore) {{
          bScore.classList.toggle("active", m === "score");
          bScore.setAttribute("aria-selected", m === "score" ? "true" : "false");
        }}
        if (bStudio) {{
          bStudio.classList.toggle("active", m === "studio");
          bStudio.setAttribute("aria-selected", m === "studio" ? "true" : "false");
        }}
        try {{ localStorage.setItem(ASP_STORAGE_KEY, m); }} catch (_) {{}}
        if (m === "studio" && typeof drawWave === "function") {{
          requestAnimationFrame(() => {{
            for (const item of ASP_TRACKS) drawWave(item.id);
          }});
        }}
      }};

      window.aspPlayTrack = function(id) {{
        const audio = getAudio(id);
        if (!audio) return;
        if (getCurrentId() === id && !audio.paused) {{
          audio.pause();
        }} else {{
          setCurrentId(id);
          pauseOthers(id);
          audio.currentTime = 0;
          audio.play();
        }}
        aspSync();
      }};

      window.aspToggleCurrent = function() {{
        const id = getCurrentId();
        const audio = getAudio(id);
        if (!audio) return;
        if (audio.paused) {{
          pauseOthers(id);
          audio.play();
        }} else {{
          audio.pause();
        }}
        aspSync();
      }};

      window.aspPrev = function() {{
        if (!ASP_TRACKS.length) return;
        const id = getCurrentId();
        const audio = getAudio(id);
        if (audio && audio.currentTime > 3.0) {{
          audio.currentTime = 0;
        }} else {{
          const prev = (id - 1 + ASP_TRACKS.length) % ASP_TRACKS.length;
          setCurrentId(prev);
          pauseOthers(prev);
          const pa = getAudio(prev);
          if (pa) {{ pa.currentTime = 0; pa.play(); }}
        }}
        aspSync();
      }};

      window.aspNext = function() {{
        if (!ASP_TRACKS.length) return;
        const id = getCurrentId();
        const next = (id + 1) % ASP_TRACKS.length;
        setCurrentId(next);
        pauseOthers(next);
        const na = getAudio(next);
        if (na) {{ na.currentTime = 0; na.play(); }}
        aspSync();
      }};

      window.aspSetMasterVol = function(val) {{
        const v = Math.min(1, Math.max(0, parseFloat(val)));
        aspMasterVol = v;
        if (v > 0.01) aspLastNonZeroVol = v;
        for (const item of ASP_TRACKS) {{
          const a = document.getElementById(item.audioId);
          if (a) a.volume = v;
          if (typeof setVolume === "function") setVolume(item.id, v);
          const sl = document.getElementById("vol-" + item.id);
          if (sl) sl.value = v.toFixed(2);
        }}
        const master = document.getElementById("asp-master-vol");
        if (master) master.value = v.toFixed(2);
        updateVolIcon(v);
      }};

      window.aspToggleMute = function() {{
        if (aspMasterVol > 0.001) {{
          window.aspSetMasterVol(0);
        }} else {{
          window.aspSetMasterVol(aspLastNonZeroVol || 0.8);
        }}
      }};

      function aspSync() {{
        const id = getCurrentId();
        const meta = ASP_TRACKS[id];
        const audio = getAudio(id);
        if (!meta || !audio) return;

        const playing = !audio.paused && !audio.ended;
        const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : meta.duration;
        const t = audio.currentTime || 0;
        const pct = dur > 0 ? Math.min(100, Math.max(0, (t / dur) * 100)) : 0;

        const shell = document.getElementById("asp-shell");
        if (shell) shell.classList.toggle("playing", playing);

        const titleEl = document.getElementById("asp-now-title");
        if (titleEl) titleEl.textContent = meta.title;

        let activeSec = "";
        if (ASP_SHOW_SECTION) {{
          for (const sec of meta.sections) {{
            if (t >= sec.start_s && t < sec.end_s) {{
              activeSec = sec.name;
              break;
            }}
          }}
        }}
        const secEl = document.getElementById("asp-now-sec");
        if (secEl) secEl.textContent = (playing && activeSec) ? activeSec : meta.subtitle;

        const curEl = document.getElementById("asp-cur-time");
        const totEl = document.getElementById("asp-tot-time");
        if (curEl) curEl.textContent = fmt(t);
        if (totEl) totEl.textContent = fmt(dur);

        const fill = document.getElementById("asp-prog-fill");
        const thumb = document.getElementById("asp-prog-thumb");
        if (fill) fill.style.width = pct + "%";
        if (thumb) thumb.style.left = pct + "%";

        for (const item of ASP_TRACKS) {{
          const row = document.getElementById("asp-row-" + item.id);
          if (!row) continue;
          const isCur = item.id === id;
          row.classList.toggle("active", isCur);
          row.classList.toggle("playing", isCur && playing);
        }}
      }}

      for (const item of ASP_TRACKS) {{
        const audio = document.getElementById(item.audioId);
        if (!audio) continue;
        audio.addEventListener("play", () => {{ setCurrentId(item.id); aspSync(); }});
        audio.addEventListener("pause", aspSync);
        audio.addEventListener("ended", aspSync);
      }}

      const progTrack = document.getElementById("asp-prog-track");
      function seekAudioTo(audio, targetTime) {{
        const safeT = Math.max(0, targetTime);
        if (audio.readyState >= 1) {{
          audio.currentTime = safeT;
        }} else {{
          const onMeta = () => {{
            audio.removeEventListener("loadedmetadata", onMeta);
            audio.currentTime = safeT;
            aspSync();
          }};
          audio.addEventListener("loadedmetadata", onMeta);
          audio.load();
        }}
      }}
      function scrubFromClientX(clientX) {{
        const id = getCurrentId();
        const meta = ASP_TRACKS[id];
        const audio = getAudio(id);
        if (!meta || !audio || !progTrack) return;
        const rect = progTrack.getBoundingClientRect();
        const frac = Math.min(1, Math.max(0, (clientX - rect.left) / Math.max(rect.width, 1)));
        const dur = (audio.duration && isFinite(audio.duration)) ? audio.duration : meta.duration;
        seekAudioTo(audio, frac * dur);
        aspSync();
      }}
      if (progTrack) {{
        let aspMoved = false;
        progTrack.addEventListener("pointerdown", (e) => {{
          aspDragging = true;
          aspMoved = false;
          progTrack.classList.add("dragging");
          progTrack.setPointerCapture(e.pointerId);
          scrubFromClientX(e.clientX);
        }});
        progTrack.addEventListener("pointermove", (e) => {{
          if (aspDragging) {{
            aspMoved = true;
            scrubFromClientX(e.clientX);
          }}
        }});
        progTrack.addEventListener("pointerup", (e) => {{
          if (aspDragging) {{
            aspDragging = false;
            progTrack.classList.remove("dragging");
            progTrack.releasePointerCapture(e.pointerId);
            if (aspMoved) scrubFromClientX(e.clientX);
          }}
        }});
      }}

      window.addEventListener("keydown", (e) => {{
        if (e.target.tagName === "INPUT" || e.target.tagName === "BUTTON") return;
        if (e.key === "n" || e.key === "N") {{
          window.aspNext();
        }} else if (e.key === "p" || e.key === "P") {{
          window.aspPrev();
        }} else if (e.key === "m" || e.key === "M") {{
          window.aspToggleMute();
        }} else if (e.key === "ArrowRight") {{
          const a = getAudio(getCurrentId());
          if (a) a.currentTime = Math.min(a.duration || a.currentTime + 5, a.currentTime + 5);
        }} else if (e.key === "ArrowLeft") {{
          const a = getAudio(getCurrentId());
          if (a) a.currentTime = Math.max(0, a.currentTime - 5);
        }}
      }});

      function loop() {{
        aspSync();
        requestAnimationFrame(loop);
      }}
      requestAnimationFrame(loop);

      let saved = ASP_DEFAULT_MODE;
      try {{
        const s = localStorage.getItem(ASP_STORAGE_KEY);
        if (s === "score" || s === "studio") saved = s;
      }} catch (_) {{}}
      updateVolIcon(aspMasterVol);
      window.aspSetMode(saved);
      aspSync();
    }})();
  </script>
"""

    return ScorePlayerAssets(
        styles_html=styles_html,
        switcher_html=switcher_html,
        body_html=body_html,
        script_html=script_html,
    )


def enhance_html_with_score_mode(
    page_html: str,
    tracks: Sequence[AlbumTrack],
    album_kicker: str = "",
    album_subtitle: str = "",
    cover_image_url: str | None = None,
    mode_labels: tuple[str, str] = ("Score Mode", "Studio Bench"),
    default_mode: str = "score",
    default_volume: float = 1.0,
    show_active_section: bool = False,
    storage_key: str = "album_score_player_mode",
    studio_hide_selectors: Sequence[str] = (".card", ".esv-card"),
    theme: ScorePlayerTheme | None = None,
    icons: ScorePlayerIcons | None = None,
) -> str:
    """Inject the centered album score player card and mode switcher into an HTML page."""
    assets = render_score_player_assets(
        tracks=tracks,
        album_kicker=album_kicker,
        album_subtitle=album_subtitle,
        cover_image_url=cover_image_url,
        mode_labels=mode_labels,
        default_mode=default_mode,
        default_volume=default_volume,
        show_active_section=show_active_section,
        storage_key=storage_key,
        studio_hide_selectors=studio_hide_selectors,
        theme=theme,
        icons=icons,
    )

    out = page_html
    if "</head>" in out:
        out = out.replace("</head>", assets.styles_html + "</head>", 1)
    if "</header>" in out:
        out = out.replace("</header>", assets.switcher_html + "</header>", 1)
        out = out.replace("</header>", "</header>\n" + assets.body_html, 1)
    elif "</body>" in out:
        out = out.replace("</body>", assets.body_html + "</body>", 1)

    if "</body>" in out:
        out = out.replace("</body>", assets.script_html + "</body>", 1)
    return out
