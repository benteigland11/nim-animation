"""Music Department Review Bench server (thin wrapper over backend-range-static-server-python)."""

from __future__ import annotations

import argparse
from pathlib import Path
import sys


def _load_range_server():
    wid = "backend-range-static-server-python"
    pkg = wid.replace("-", "_")
    candidates = [
        Path.cwd() / "cg" / pkg / "src",
        Path.cwd() / "cg" / wid / "src",
        Path(__file__).resolve().parents[2] / "Widget_Library" / "backend" / wid / "src",
    ]
    for src in candidates:
        if src.is_dir():
            if str(src) not in sys.path:
                sys.path.insert(0, str(src))
            break
    from range_static_server import create_range_server  # noqa: E402
    return create_range_server


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=8765)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--directory", default=".")
    args = parser.parse_args()

    create_range_server = _load_range_server()
    server = create_range_server(directory=args.directory, host=args.bind, port=args.port, quiet=True)
    print(f"Serving Music Review Bench on http://{args.bind}:{args.port}/review.html", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()


if __name__ == "__main__":
    main()
