"""Fast offline zero-rot verifier for harness docs, skills, CLI pointers, and docs/EXAMPLES.md."""
from __future__ import annotations

import argparse
import re
import runpy
import subprocess
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SCULPT = runpy.run_path(str(ROOT / "sculpt"))

REPO_PATH_PREFIXES = (
    "src/",
    "examples/",
    "tests/",
    "docs/",
    "departments/",
    ".cartograph/departments/",
    ".agents/",
    "cg/",
    "tools/",
    "physics/",
)

WAYFINDING_SKILLS = ("compose-scene", "sculpt-craft", "lookdev-and-audio")
MAX_AGENTS_LINES = 45
MAX_PIPELINES_LINES = 140
MAX_WAYFINDING_SKILL_LINES = 75
MIN_EXAMPLES_COUNT = 25

PLACEHOLDER_ARGS = {
    "shot.nim",
    "beats.nim",
    "demo.nim",
    "scene.nim",
    "plan.nim",
    "my_scene.nim",
}

FENCE_RE = re.compile(r"^\s*(`{3,}|~{3,})")
# Matches both [label](target) and image links ![alt](target), including nested [![alt](img)](target).
MD_LINK_TARGET_RE = re.compile(r"\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
INLINE_CODE_RE = re.compile(r"`([^`\n]+)`")
BRACE_GROUP_RE = re.compile(r"\{([^{}]+)\}")
SCULPT_SUBCMD_RE = re.compile(r"(?<![\w/.-])\./sculpt\s+([a-z][a-z0-9-]*)")
SCULPT_CMD_LINE_RE = re.compile(r"(?<![\w/.-])\./sculpt\s+([^\n`]+)")
DOMAIN_FLAG_RE = re.compile(r"--domain(?:=|\s+)([A-Za-z0-9_<>{}|-]+)")


def harness_markdown_files() -> list[Path]:
    files = [
        ROOT / "README.md",
        ROOT / "AGENTS.md",
        ROOT / "docs/EXAMPLES.md",
        ROOT / "docs/PIPELINES.md",
    ]
    skills_dir = ROOT / ".agents/skills"
    if skills_dir.is_dir():
        files.extend(sorted(skills_dir.glob("*/SKILL.md")))
    return [p for p in files if p.is_file()]


def strip_fenced_blocks(text: str) -> list[tuple[int, str]]:
    """Return (1-based line_no, line) outside fenced code blocks."""
    out: list[tuple[int, str]] = []
    in_fence = False
    fence_char = ""
    fence_len = 0
    for lineno, line in enumerate(text.splitlines(), 1):
        m = FENCE_RE.match(line)
        if m:
            tok = m.group(1)
            if not in_fence:
                in_fence = True
                fence_char = tok[0]
                fence_len = len(tok)
            elif tok[0] == fence_char and len(tok) >= fence_len:
                in_fence = False
            continue
        if not in_fence:
            out.append((lineno, line))
    return out


def expand_braces(path_str: str) -> list[str]:
    """Expand simple brace lists like departments/{lookdev,voice}/DEPARTMENT.md."""
    m = BRACE_GROUP_RE.search(path_str)
    if not m:
        return [path_str]
    inner = m.group(1)
    if "," not in inner:
        return [path_str]
    prefix = path_str[:m.start()]
    suffix = path_str[m.end():]
    results: list[str] = []
    for option in inner.split(","):
        results.extend(expand_braces(prefix + option.strip() + suffix))
    return results


def is_placeholder_token(token: str) -> bool:
    if not token:
        return True
    if any(ch in token for ch in ("<", ">", "*", "?", "{", "}", "|", "$")):
        return True
    if token.isupper() and len(token) >= 2:
        return True
    if token in PLACEHOLDER_ARGS:
        return True
    return False


def live_cli_subcommands() -> tuple[set[str], dict[str, set[str]]]:
    """Introspect live subcommands and --domain choices directly from ./sculpt."""
    parser, _ = SCULPT["build_parser"]()
    subcommands: set[str] = set()
    domain_choices: dict[str, set[str]] = {}
    for action in parser._actions:
        if isinstance(action, argparse._SubParsersAction):
            for name, subparser in action.choices.items():
                subcommands.add(name)
                for sub_act in subparser._actions:
                    if "--domain" in getattr(sub_act, "option_strings", ()):
                        if sub_act.choices:
                            domain_choices[name] = set(sub_act.choices)
    return subcommands, domain_choices


class HarnessLinksTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.files = harness_markdown_files()
        cls.topics = SCULPT["catalog"](strict=True)
        cls.subcommands, cls.domain_choices = live_cli_subcommands()
        cls.valid_domains = set(SCULPT["DOMAINS"])

    def test_relative_markdown_links_resolve(self) -> None:
        broken: list[str] = []
        for md in self.files:
            rel_md = md.relative_to(ROOT)
            for lineno, line in strip_fenced_blocks(md.read_text(encoding="utf-8")):
                for raw_target in MD_LINK_TARGET_RE.findall(line):
                    if raw_target.startswith(("http://", "https://", "mailto:", "#")):
                        continue
                    target_no_frag = raw_target.split("#", 1)[0].split("?", 1)[0]
                    if not target_no_frag:
                        continue
                    resolved = (md.parent / target_no_frag).resolve()
                    if not resolved.is_relative_to(ROOT) or not resolved.exists():
                        broken.append(f"{rel_md}:{lineno}: broken link target {raw_target!r}")
        self.assertEqual(broken, [], "\n".join(broken))

    def test_backticked_repo_paths_exist(self) -> None:
        broken: list[str] = []
        for md in self.files:
            rel_md = md.relative_to(ROOT)
            for lineno, line in strip_fenced_blocks(md.read_text(encoding="utf-8")):
                for span in INLINE_CODE_RE.findall(line):
                    cand = span.strip()
                    if not cand or any(ch.isspace() for ch in cand):
                        continue
                    if not cand.startswith(REPO_PATH_PREFIXES):
                        continue
                    # Strip optional :line or :line-line suffix
                    cand = re.sub(r":\d+(?:-\d+)?$", "", cand)
                    if any(ch in cand for ch in ("<", ">", "*", "?", "$")):
                        continue
                    # Ignore single-item brace placeholders like {name}
                    if "{" in cand and "," not in cand:
                        continue
                    for expanded in expand_braces(cand):
                        resolved = (ROOT / expanded).resolve()
                        if not resolved.is_relative_to(ROOT) or not resolved.exists():
                            broken.append(f"{rel_md}:{lineno}: missing repo path `{expanded}` (from `{span}`)")
        self.assertEqual(broken, [], "\n".join(broken))

    def test_sculpt_subcommands_exist(self) -> None:
        broken: list[str] = []
        for md in self.files:
            rel_md = md.relative_to(ROOT)
            for lineno, line in enumerate(md.read_text(encoding="utf-8").splitlines(), 1):
                for subcmd in SCULPT_SUBCMD_RE.findall(line):
                    if subcmd not in self.subcommands:
                        broken.append(f"{rel_md}:{lineno}: unknown ./sculpt subcommand {subcmd!r}")
        self.assertEqual(broken, [], "\n".join(broken))

    def test_sculpt_show_and_test_targets_resolve(self) -> None:
        lookup = SCULPT["lookup"]
        resolve_test_file = SCULPT["resolve_test_file"]
        broken: list[str] = []
        for md in self.files:
            rel_md = md.relative_to(ROOT)
            for lineno, line in enumerate(md.read_text(encoding="utf-8").splitlines(), 1):
                for cmd_tail in SCULPT_CMD_LINE_RE.findall(line):
                    # Cut at comments or shell separators
                    segment = re.split(r"[#;|&]|(?:\s+->\s+)", cmd_tail, maxsplit=1)[0].strip()
                    tokens = segment.split()
                    if len(tokens) < 2 or tokens[0] not in ("show", "test"):
                        continue
                    verb = tokens[0]
                    # Find first positional token (skip flags and flag arguments like --channel production)
                    pos_arg = None
                    i = 1
                    while i < len(tokens):
                        tok = tokens[i].strip(",.)\"'")
                        if tok in ("--channel", "--limit"):
                            i += 2
                            continue
                        if tok.startswith("-"):
                            i += 1
                            continue
                        pos_arg = tok
                        break
                    if not pos_arg or is_placeholder_token(pos_arg):
                        continue
                    if verb == "show":
                        if not lookup(self.topics, pos_arg):
                            broken.append(f"{rel_md}:{lineno}: `./sculpt show {pos_arg}` does not match any catalog topic or symbol")
                    elif verb == "test":
                        topic = self.topics.get(pos_arg)
                        has_topic_test = topic is not None and topic.test is not None
                        has_file_test = resolve_test_file(pos_arg) is not None
                        if not has_topic_test and not has_file_test:
                            broken.append(f"{rel_md}:{lineno}: `./sculpt test {pos_arg}` has no linked topic test or tests/ file")
        self.assertEqual(broken, [], "\n".join(broken))

    def test_sculpt_domain_flags_valid(self) -> None:
        broken: list[str] = []
        for md in self.files:
            rel_md = md.relative_to(ROOT)
            for lineno, line in enumerate(md.read_text(encoding="utf-8").splitlines(), 1):
                # Check command-scoped --domain flags first
                for cmd_tail in SCULPT_CMD_LINE_RE.findall(line):
                    segment = re.split(r"[#;|&]", cmd_tail, maxsplit=1)[0].strip()
                    tokens = segment.split()
                    if not tokens or tokens[0] not in self.domain_choices:
                        continue
                    subcmd = tokens[0]
                    allowed = self.domain_choices[subcmd]
                    for dom in DOMAIN_FLAG_RE.findall(segment):
                        dom_clean = dom.strip(",.)\"'")
                        if is_placeholder_token(dom_clean):
                            continue
                        if dom_clean not in allowed:
                            broken.append(f"{rel_md}:{lineno}: invalid --domain {dom_clean!r} for ./sculpt {subcmd}")
                # Also check standalone inline `--domain <d>` mentions outside code fences
                for span in INLINE_CODE_RE.findall(line):
                    if "./sculpt" in span:
                        continue
                    for dom in DOMAIN_FLAG_RE.findall(span):
                        dom_clean = dom.strip(",.)\"'")
                        if is_placeholder_token(dom_clean):
                            continue
                        if dom_clean not in (self.valid_domains | {"all"}):
                            broken.append(f"{rel_md}:{lineno}: invalid standalone --domain {dom_clean!r}")
        self.assertEqual(broken, [], "\n".join(broken))

    def test_examples_catalog_strict_and_populated(self) -> None:
        entries = SCULPT["examples_catalog"](strict=True)
        self.assertGreaterEqual(
            len(entries),
            MIN_EXAMPLES_COUNT,
            f"Expected at least {MIN_EXAMPLES_COUNT} verified examples in docs/EXAMPLES.md, got {len(entries)}",
        )

    def test_pipelines_menu_linked_and_cli_works(self) -> None:
        pipelines_md = ROOT / "docs/PIPELINES.md"
        self.assertTrue(pipelines_md.is_file(), "Missing studio Pipelines Menu: docs/PIPELINES.md")
        pipelines_text = pipelines_md.read_text(encoding="utf-8")
        pipelines_lines = pipelines_text.splitlines()
        self.assertLessEqual(
            len(pipelines_lines),
            MAX_PIPELINES_LINES,
            f"docs/PIPELINES.md is {len(pipelines_lines)} lines (budget <= {MAX_PIPELINES_LINES})",
        )

        agents_text = (ROOT / "AGENTS.md").read_text(encoding="utf-8")
        self.assertIn("docs/PIPELINES.md", agents_text)
        self.assertIn("./sculpt pipelines", agents_text)

        proc = subprocess.run(
            [sys.executable, str(ROOT / "sculpt"), "pipelines"],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(proc.returncode, 0, proc.stderr)
        self.assertEqual(proc.stdout.strip(), pipelines_text.strip())
        for heading in (
            "Pipeline Selection Matrix",
            "Pipeline 1",
            "Pipeline 2",
            "Pipeline 3",
            "Pipeline 4",
            "Adding a New Pipeline",
        ):
            self.assertIn(heading, proc.stdout)

        brief_proc = subprocess.run(
            [sys.executable, str(ROOT / "sculpt"), "brief"],
            cwd=ROOT,
            capture_output=True,
            text=True,
        )
        self.assertEqual(brief_proc.returncode, 0, brief_proc.stderr)
        top_five = "\n".join(brief_proc.stdout.splitlines()[:5])
        self.assertIn("./sculpt pipelines", top_five)
        self.assertIn("docs/PIPELINES.md", top_five)

    def test_line_budgets(self) -> None:
        agents_lines = len((ROOT / "AGENTS.md").read_text(encoding="utf-8").splitlines())
        self.assertLessEqual(
            agents_lines,
            MAX_AGENTS_LINES,
            f"AGENTS.md is {agents_lines} lines (budget <= {MAX_AGENTS_LINES})",
        )
        for skill in WAYFINDING_SKILLS:
            skill_path = ROOT / ".agents/skills" / skill / "SKILL.md"
            self.assertTrue(skill_path.is_file(), f"Missing wayfinding skill: {skill_path.relative_to(ROOT)}")
            n_lines = len(skill_path.read_text(encoding="utf-8").splitlines())
            self.assertLessEqual(
                n_lines,
                MAX_WAYFINDING_SKILL_LINES,
                f"{skill_path.relative_to(ROOT)} is {n_lines} lines (budget <= {MAX_WAYFINDING_SKILL_LINES})",
            )


if __name__ == "__main__":
    unittest.main()
