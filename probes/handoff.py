"""Check the dispatch manifest against the actual shared declarations and playbook."""
from pathlib import Path
from graphlib import TopologicalSorter
import json
import re

jobs = json.loads(Path("contracts/work.json").read_text())["jobs"]
book = Path("SWARM.md").read_text()
ports = re.findall(r"^  (\w+)\* = proc\(", Path("contracts/ports.nim").read_text(), re.M)
ids = {j["id"] for j in jobs}
if len(jobs) != len(ids) or len(jobs) != len({j["owner"] for j in jobs}):
    raise ValueError("duplicate ticket or ownership")
assigned = []
for j in jobs:
    if not set(j["needs"]) <= ids or f'### {j["id"]} —' not in book:
        raise ValueError(j)
    for name, port in j["ports"].items():
        line = next(s for s in book.splitlines() if s.startswith(f'| src/{j["owner"]}/api.nim |'))
        if f"{name} → {port}" not in line or not line.endswith(f'| {j["id"]} |'):
            raise ValueError(line)
        assigned.append(port)
if sorted(assigned) != sorted(ports):
    raise ValueError("missing or duplicated port assignment")
tuple(TopologicalSorter({j["id"]: j["needs"] for j in jobs}).static_order())
for doc in Path(".").glob("*.md"):
    for link in re.findall(r"\]\(([^)]+)\)", doc.read_text()):
        if "://" not in link and not (doc.parent / link).exists():
            raise ValueError(f"{doc} links to missing {link}")
print(f"{len(jobs)} owners, acyclic work graph, {len(ports)} ports assigned once, local links OK")
