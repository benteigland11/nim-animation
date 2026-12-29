#!/usr/bin/env python3
"""Canonical 5-shot Photorealism Benchmark orchestrator for the LookDev Department."""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import metrics as lk_metrics
import review as lk_review


def run_bench(project_root: Path, out_dir: Path, preset: str, shots: list[str], extra_flags: list[str]) -> dict:
    cfg = json.loads((HERE / "workstation.json").read_text())
    if preset not in cfg["presets"]:
        raise ValueError(f"Unknown preset {preset}; expected one of {list(cfg['presets'])}")
    p = cfg["presets"][preset]
    out_dir.mkdir(parents=True, exist_ok=True)

    bin_path = Path("/tmp/nim_anim_build/bin/photoreal_bench")
    bin_path.parent.mkdir(parents=True, exist_ok=True)
    nim_src = project_root / "benchmarks/photoreal/bench.nim"
    if not nim_src.exists():
        raise FileNotFoundError(f"Missing benchmark driver: {nim_src}")

    compile_cmd = [
        "nim",
        "c",
        "-d:release",
        "--hints:off",
        f"--path:{project_root / 'src'}",
        f"--path:{project_root}",
        "--nimcache:/tmp/nim_anim_build/nimcache_photoreal_bench",
        f"-o:{bin_path}",
        *extra_flags,
        str(nim_src),
    ]
    t0 = time.perf_counter()
    subprocess.run(compile_cmd, cwd=project_root, check=True)
    compile_s = round(time.perf_counter() - t0, 3)

    run_cmd = [
        str(bin_path),
        str(out_dir),
        ",".join(shots),
        str(p["width"]),
        str(p["spp"]),
        str(p["portrait_spp"]),
        str(p["portrait_cells"]),
        str(p["portrait_hair"]),
        str(p["motion_frames"]),
        str(p["motion_spp"]),
        str(p["bounces"]),
        str(p["workers"]),
    ]
    t1 = time.perf_counter()
    subprocess.run(run_cmd, cwd=project_root, check=True)
    render_s = round(time.perf_counter() - t1, 3)

    bench_manifest = json.loads((out_dir / "bench_run.json").read_text())
    report = {
        "preset": preset,
        "compile_sec": compile_s,
        "render_sec": render_s,
        "shots": {},
    }
    sheet_items: list[tuple[str, Path]] = []

    for shot_name, info in bench_manifest["shots"].items():
        entry = dict(info)
        if info["kind"] == "still":
            png_path = Path(info["png"])
            lin_path = Path(info["lin"])
            entry["metrics"] = {
                "display": lk_metrics.analyze_display(png_path, lin_path),
                "linear": lk_metrics.analyze_linear(lin_path),
            }
            sheet_items.append((f"{shot_name} ({info['render_ms']}ms)", png_path))
        elif info["kind"] == "sequence":
            frame_pngs = [Path(f) for f in info["frames"]]
            entry["metrics"] = {
                "temporal": lk_metrics.analyze_sequence(frame_pngs),
                "first_frame": lk_metrics.analyze_display(frame_pngs[0], Path(info["first_lin"])),
                "first_linear": lk_metrics.analyze_linear(Path(info["first_lin"])),
            }
            mid_idx = len(frame_pngs) // 2
            sheet_items.append(
                (f"{shot_name} f{mid_idx} ({info['render_ms']}ms)", frame_pngs[mid_idx])
            )
        report["shots"][shot_name] = entry

    if "bench_colorchecker_kdwarf" in report["shots"] and "bench_colorchecker_g2v" in report["shots"]:
        a = Path(report["shots"]["bench_colorchecker_kdwarf"]["png"])
        b = Path(report["shots"]["bench_colorchecker_g2v"]["png"])
        report["illuminant_swap_diff"] = lk_metrics.compare_display(a, b)

    if sheet_items:
        sheet_path = out_dir / "contact_sheet.png"
        lk_review.build_contact_sheet(
            sheet_items,
            sheet_path,
            cols=3 if len(sheet_items) >= 5 else 2,
            tile_w=min(576, p["width"]),
            header=f"Photorealism Benchmark [{preset}] - total {render_s:.2f}s",
        )
        report["contact_sheet"] = str(sheet_path)

    (out_dir / "metrics.json").write_text(json.dumps(report, indent=2) + "\n")
    return report


def main() -> int:
    ap = argparse.ArgumentParser(description="Run canonical Photorealism Benchmark Suite")
    ap.add_argument("--project", type=Path, default=Path.cwd())
    ap.add_argument("--out", type=Path, required=True)
    ap.add_argument("--preset", default="draft", choices=["draft", "proof", "hero"])
    ap.add_argument(
        "--shots",
        default="colorchecker,wetstone,portrait,window_volume,motion",
        help="Comma-separated shots to run",
    )
    ap.add_argument("--nim-flag", action="append", default=[])
    args = ap.parse_args()
    shots = [s.strip() for s in args.shots.split(",") if s.strip()]
    report = run_bench(args.project.resolve(), args.out.resolve(), args.preset, shots, args.nim_flag)
    print(json.dumps(report, indent=2))
    return 0


if __name__ == "__main__":
    sys.exit(main())
