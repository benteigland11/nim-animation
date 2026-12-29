"""Workstation doctor for the Sound Design Department."""

from __future__ import annotations

import importlib
import json
import os
from pathlib import Path
import shutil
import sys


DEPT_DIR = Path(__file__).resolve().parent


def load_workstation() -> dict:
    with open(DEPT_DIR / "workstation.json", encoding="utf-8") as f:
        return json.load(f)


def check_workstation() -> dict:
    cfg = load_workstation()
    report = {
        "department": "sound-design",
        "ok": True,
        "binaries": {},
        "python_packages": {},
    }

    for name, expected in cfg.get("binaries", {}).items():
        found = expected if os.path.isfile(expected) else shutil.which(name)
        ok = bool(found)
        report["binaries"][name] = {"ok": ok, "path": found}
        if name in ("sox", "ffmpeg") and not ok:
            report["ok"] = False

    for pkg in cfg.get("python_packages", []):
        try:
            mod = importlib.import_module(pkg)
            ver = getattr(mod, "__version__", "installed")
            report["python_packages"][pkg] = {"ok": True, "version": str(ver)}
        except ImportError:
            report["python_packages"][pkg] = {"ok": False, "version": None}
            report["ok"] = False

    return report


def main() -> None:
    res = check_workstation()
    print(json.dumps(res, indent=2))
    sys.exit(0 if res["ok"] else 1)


if __name__ == "__main__":
    main()
