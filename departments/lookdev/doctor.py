#!/usr/bin/env python3
"""Workstation readiness check for the LookDev & Photorealism Department."""
from __future__ import annotations

import ctypes
import json
import os
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent


def check_binary(name: str) -> tuple[bool, str]:
    path = shutil.which(name)
    if not path:
        return False, "missing"
    try:
        out = subprocess.check_output(
            [path, "--version"], stderr=subprocess.STDOUT, text=True, timeout=5
        )
        first = out.strip().splitlines()[0] if out.strip() else path
        return True, f"{path} ({first[:72]})"
    except Exception:
        return True, path


def check_library(soname: str) -> tuple[bool, str]:
    try:
        ctypes.CDLL(soname)
        return True, f"loaded {soname}"
    except OSError as exc:
        return False, str(exc)


def main() -> int:
    cfg = json.loads((HERE / "workstation.json").read_text())
    ok = True
    print("=== LookDev Department Doctor ===")

    print("\n[Binaries]")
    required_bins = {"nim", "gcc", "python3"}
    for label, cmd in cfg["binaries"].items():
        present, detail = check_binary(cmd)
        status = "OK" if present else ("FAIL" if label in required_bins else "WARN")
        if status == "FAIL":
            ok = False
        print(f"  {status:4s} {label:18s}: {detail}")

    print("\n[Native Libraries]")
    required_libs = {"embree"}
    for label, soname in cfg["libraries"].items():
        present, detail = check_library(soname)
        status = "OK" if present else ("FAIL" if label in required_libs else "WARN")
        if status == "FAIL":
            ok = False
        print(f"  {status:4s} {label:18s}: {detail}")

    print("\n[Python Packages]")
    for pkg in ("PIL", "numpy"):
        try:
            mod = __import__(pkg)
            ver = getattr(mod, "__version__", "installed")
            print(f"  OK   {pkg:18s}: {ver}")
        except ImportError:
            status = "FAIL" if pkg == "PIL" else "WARN"
            if status == "FAIL":
                ok = False
            print(f"  {status:4s} {pkg:18s}: missing")

    print("\n[GPU Render Nodes]")
    for gpu in cfg.get("gpus", []):
        node = gpu["drm_render"]
        exists = os.path.exists(node)
        rw = os.access(node, os.R_OK | os.W_OK) if exists else False
        state = "RW" if rw else ("EXISTS (sandboxed/restricted)" if exists else "not visible")
        print(f"  INFO {gpu['name']:28s}: {node} [{state}]")

    print("\nSummary:", "READY" if ok else "MISSING REQUIRED DEPENDENCIES")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
