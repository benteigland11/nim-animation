"""Reel composition timeline resolver.

This module turns an ordered list of clip declarations plus lane items into a
deterministic edit decision timeline. It does not read files, probe media, or
render anything; callers supply durations and asset references.
"""
from __future__ import annotations

from dataclasses import asdict, dataclass, field
from typing import Any, Mapping, Sequence


@dataclass(frozen=True)
class TimelineClip:
    """Resolved visual clip placement in the global reel."""

    clip_id: str
    start: float
    end: float
    duration: float
    source_start: float = 0.0
    source_end: float | None = None
    metadata: dict[str, Any] = field(default_factory=dict)


@dataclass(frozen=True)
class TimelineItem:
    """Resolved lane item placement in the global reel."""

    lane: str
    label: str
    asset: str
    start: float
    end: float
    duration: float
    volume: float = 1.0
    clip_id: str | None = None
    source_offset: float = 0.0
    profile: str = "default"
    metadata: dict[str, Any] = field(default_factory=dict)


@dataclass(frozen=True)
class TimelineTrack:
    """A named lane containing resolved timeline items."""

    id: str
    name: str
    lane: str
    items: tuple[TimelineItem, ...]


@dataclass(frozen=True)
class ReelComposition:
    """Fully resolved reel composition."""

    clips: tuple[TimelineClip, ...]
    tracks: tuple[TimelineTrack, ...]
    duration: float

    def to_dict(self) -> dict[str, Any]:
        """Return a JSON-serializable composition payload."""
        return {
            "clips": [asdict(clip) for clip in self.clips],
            "tracks": [
                {
                    "id": track.id,
                    "name": track.name,
                    "lane": track.lane,
                    "items": [asdict(item) for item in track.items],
                }
                for track in self.tracks
            ],
            "duration": self.duration,
        }


class ReelCompositionError(ValueError):
    """Raised when an input edit decision list is malformed."""


def _string(value: Any, *, field_name: str) -> str:
    if not isinstance(value, str) or not value:
        raise ReelCompositionError(f"{field_name} must be a non-empty string")
    return value


def _number(value: Any, *, field_name: str, default: float | None = None) -> float:
    if value is None:
        if default is None:
            raise ReelCompositionError(f"{field_name} is required")
        return default
    try:
        return float(value)
    except (TypeError, ValueError) as exc:
        raise ReelCompositionError(f"{field_name} must be a number") from exc


def _metadata(item: Mapping[str, Any], excluded: set[str]) -> dict[str, Any]:
    return {str(key): value for key, value in item.items() if key not in excluded}


def _clip_id(item: Mapping[str, Any]) -> str:
    raw = item.get("clip_id", item.get("clip", item.get("scene")))
    return _string(raw, field_name="clip_id")


def resolve_clips(clips: Sequence[Mapping[str, Any]]) -> tuple[TimelineClip, ...]:
    """Resolve ordered visual clip declarations into global boundaries."""
    resolved: list[TimelineClip] = []
    cursor = 0.0
    for index, item in enumerate(clips, start=1):
        clip_id = _clip_id(item)
        source_start = _number(item.get("source_start", item.get("in")), field_name=f"clip {index} source_start", default=0.0)
        source_end_raw = item.get("source_end", item.get("out"))
        source_end = None if source_end_raw is None else _number(source_end_raw, field_name=f"clip {index} source_end")
        if "duration" in item:
            duration = _number(item.get("duration"), field_name=f"clip {index} duration")
        elif source_end is not None:
            duration = source_end - source_start
        else:
            raise ReelCompositionError(f"clip {index} missing duration or source_end")
        if duration <= 0:
            raise ReelCompositionError(f"clip {index} duration must be greater than zero")
        end = cursor + duration
        resolved.append(TimelineClip(
            clip_id=clip_id,
            start=cursor,
            end=end,
            duration=duration,
            source_start=source_start,
            source_end=source_end,
            metadata=_metadata(item, {"clip_id", "clip", "scene", "source_start", "source_end", "in", "out", "duration"}),
        ))
        cursor = end
    return tuple(resolved)


def _clip_index(clips: Sequence[TimelineClip]) -> dict[str, TimelineClip]:
    index: dict[str, TimelineClip] = {}
    for clip in clips:
        if clip.clip_id in index:
            raise ReelCompositionError(f"duplicate clip_id {clip.clip_id!r}")
        index[clip.clip_id] = clip
    return index


def _trim_to_clip(start: float, duration: float, clip: TimelineClip, offset: float) -> tuple[float, float]:
    max_visible = max(0.0, clip.duration - offset)
    visible = max(0.0, min(duration, max_visible))
    return start, start + visible


def resolve_lane_items(
    lane: str,
    items: Sequence[Mapping[str, Any]],
    clips: Sequence[TimelineClip],
    *,
    default_profile: str = "default",
    default_duration: float | None = None,
    default_asset_from_clip: bool = False,
) -> tuple[TimelineItem, ...]:
    """Resolve lane items against global clip boundaries.

    Items with ``clip_id``/``clip`` are placed relative to a clip. Items without
    a clip use absolute ``start`` and either ``duration`` or ``end``.
    """
    by_id = _clip_index(clips)
    resolved: list[TimelineItem] = []
    for index, item in enumerate(items, start=1):
        clip_raw = item.get("clip_id", item.get("clip", item.get("scene")))
        clip_id = str(clip_raw) if clip_raw is not None else None
        clip = by_id.get(clip_id) if clip_id is not None else None
        if clip_id is not None and clip is None:
            raise ReelCompositionError(f"{lane} item {index} references unknown clip_id {clip_id!r}")

        offset = _number(item.get("offset"), field_name=f"{lane} item {index} offset", default=0.0)
        if clip is not None:
            start = clip.start + offset
            fallback_duration = clip.duration - offset
        else:
            start = _number(item.get("start"), field_name=f"{lane} item {index} start", default=0.0)
            fallback_duration = default_duration

        if "duration" in item:
            duration = _number(item.get("duration"), field_name=f"{lane} item {index} duration")
        elif "end" in item:
            duration = _number(item.get("end"), field_name=f"{lane} item {index} end") - start
        elif fallback_duration is not None:
            duration = fallback_duration
        else:
            raise ReelCompositionError(f"{lane} item {index} missing duration or end")

        if duration <= 0:
            continue
        if clip is not None:
            start, end = _trim_to_clip(start, duration, clip, offset)
            duration = end - start
            if duration <= 0:
                continue
        else:
            end = start + duration

        asset_value = item.get("asset", item.get("path"))
        if asset_value is None and default_asset_from_clip and clip_id is not None:
            asset_value = clip_id
        if asset_value is None and lane == "agent_comments":
            asset_value = "comment"
        asset = _string(asset_value, field_name=f"{lane} item {index} asset")
        default_label = f"{clip_id} {lane}" if clip_id else f"{lane} {index}"
        label = str(item.get("label") or (item.get("comment") if lane == "agent_comments" else None) or default_label)
        profile = str(item.get("profile") or default_profile)
        volume = _number(item.get("volume"), field_name=f"{lane} item {index} volume", default=1.0)
        source_offset = _number(item.get("source_offset"), field_name=f"{lane} item {index} source_offset", default=0.0)
        excluded = {
            "asset", "path", "clip_id", "clip", "scene", "offset", "start", "end",
            "duration", "label", "profile", "volume", "source_offset",
        }
        resolved.append(TimelineItem(
            lane=lane,
            label=label,
            asset=asset,
            start=start,
            end=end,
            duration=duration,
            volume=volume,
            clip_id=clip_id,
            source_offset=source_offset,
            profile=profile,
            metadata=_metadata(item, excluded),
        ))
    return tuple(resolved)


def compose_reel_timeline(
    clips: Sequence[Mapping[str, Any]],
    lanes: Mapping[str, Sequence[Mapping[str, Any]]] | None = None,
    *,
    lane_names: Mapping[str, str] | None = None,
) -> ReelComposition:
    """Resolve a reel composition from generic clip and lane declarations."""
    resolved_clips = resolve_clips(clips)
    total_duration = sum(clip.duration for clip in resolved_clips)
    lane_names = lane_names or {}
    tracks: list[TimelineTrack] = []
    for index, (lane, lane_items) in enumerate((lanes or {}).items(), start=1):
        default_profile = {
            "dialogue": "vocal_clarity",
            "sfx": "impact_sfx",
            "music": "vibrant_bed",
        }.get(lane, "default")
        default_asset_from_clip = lane == "dialogue"
        items = resolve_lane_items(
            lane,
            lane_items,
            resolved_clips,
            default_profile=default_profile,
            default_duration=total_duration if lane == "music" else None,
            default_asset_from_clip=default_asset_from_clip,
        )
        if items:
            tracks.append(TimelineTrack(
                id=f"t{index}",
                name=lane_names.get(lane, lane.title()),
                lane=lane,
                items=items,
            ))
    return ReelComposition(clips=resolved_clips, tracks=tuple(tracks), duration=total_duration)


def reel_composition(value: Mapping[str, Any]) -> dict[str, Any]:
    """Compatibility wrapper returning a serializable composition payload."""
    clips = value.get("clips", [])
    lanes = value.get("lanes", {})
    if not isinstance(clips, Sequence):
        raise ReelCompositionError("clips must be a sequence")
    if not isinstance(lanes, Mapping):
        raise ReelCompositionError("lanes must be a mapping")
    return compose_reel_timeline(clips, lanes).to_dict()
