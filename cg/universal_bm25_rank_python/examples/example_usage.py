"""
Example usage of BM25 Rank: rank notes by relevance and find related notes.
Runs offline with hardcoded data.
"""
import os
import sys

sys.path.insert(0, os.path.join(os.path.dirname(__file__), ".."))
from src.bm25_rank import Bm25Index  # noqa: E402

notes = {
    "hairline-stroke": ("Dashed hairline stroke fidelity", "Zero-width strokes render one device pixel wide; dash phase resets per subpath."),
    "dxf-export": ("DXF polyline export", "LWPOLYLINE output in millimetres with layers from markup subjects."),
    "tile-abi": ("Zero-copy tile ABI", "lb_render_tile writes RGBA pixels into caller-owned buffers."),
    "dash-phase": ("Dash phase across subpaths", "PDF dash arrays restart at each subpath; hairline dashes need device-space phase."),
}

index = Bm25Index({"title": 3.0, "body": 1.0})
for note_id, (title, body) in notes.items():
    index.add(note_id, {"title": title, "body": body})

task = "Fix dashed hairlines disappearing at Arch D zoom"
print(f"Task: {task}")
for hit in index.search(task, limit=3):
    print(f"  {hit.score:6.3f}  {hit.doc_id:16s} matched={list(hit.matched)}")

print("\nRelated to hairline-stroke:")
for hit in index.related("hairline-stroke", limit=2):
    print(f"  {hit.score:6.3f}  {hit.doc_id}")
