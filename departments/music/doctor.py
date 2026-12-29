"""Workstation doctor for the Music Department."""

from __future__ import annotations

import json
import os
from pathlib import Path
import shutil
import sys


DEPT_DIR = Path(__file__).resolve().parent


def load_workstation() -> dict:
    with open(DEPT_DIR / "workstation.json", encoding="utf-8") as f:
        return json.loads(f.read().replace("~/", f"{Path.home()}/"))


def check_workstation() -> dict:
    cfg = load_workstation()
    report = {"department": "music", "ok": True, "binaries": {}, "soundfonts": {}}

    for name, expected in cfg.get("binaries", {}).items():
        found = expected if os.path.isfile(expected) else shutil.which(name)
        ok = bool(found)
        report["binaries"][name] = {"ok": ok, "path": found}
        if name in ("fluidsynth", "sox") and not ok:
            report["ok"] = False

    for name, path in cfg.get("soundfonts", {}).items():
        exists = os.path.isfile(path)
        size_mb = round(os.path.getsize(path) / (1024 * 1024), 1) if exists else 0.0
        report["soundfonts"][name] = {"ok": exists, "path": path, "size_mb": size_mb}
        if name == "default" and not exists:
            report["ok"] = False

    return report


def main() -> None:
    res = check_workstation()
    print(json.dumps(res, indent=2))
    sys.exit(0 if res["ok"] else 1)


if __name__ == "__main__":
    main()
