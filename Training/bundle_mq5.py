#!/usr/bin/env python3
"""
bundle_mq5.py - Consolidate OmniBrain_MAAT.mq5 and all Include/**/*.mqh
dependencies into a single standalone OmniBrain_MAAT.mq5 file.

Models/ remain external (loaded at runtime from MQL5/Files/Models or
Common/Files/Models and declared via #property tester_file).
Include/ remains intact for Tests/*.mq5.
"""

from __future__ import annotations

import argparse
import re
from pathlib import Path

INCLUDE_RE = re.compile(r'^\s*#include\s+"([^"]+)"\s*(?://.*)?$')
IFNDEF_RE = re.compile(r'^\s*#ifndef\s+(__OB_MAAT_[A-Z0-9_]+__)\s*$')
DEFINE_GUARD_RE = re.compile(r'^\s*#define\s+(__OB_MAAT_[A-Z0-9_]+__)\s*$')
ENDIF_RE = re.compile(r'^\s*#endif\b.*$')


def resolve_include_order(entry_file: Path, repo_root: Path) -> list[Path]:
    """Return all .mqh dependencies in DFS post-order (topological order)."""
    visited: set[Path] = set()
    visiting: set[Path] = set()
    ordered: list[Path] = []

    def dfs(current: Path, is_root: bool = False) -> None:
        resolved = current.resolve()
        if resolved in visited:
            return
        if resolved in visiting:
            raise RuntimeError(f"Circular #include detected involving {resolved}")
        visiting.add(resolved)

        text = resolved.read_text(encoding="utf-8-sig")
        for line in text.splitlines():
            m = INCLUDE_RE.match(line)
            if not m:
                continue
            rel = m.group(1).replace("\\", "/")
            target = (resolved.parent / rel).resolve()
            if not target.exists():
                target = (repo_root / rel).resolve()
            if not target.exists():
                raise FileNotFoundError(f"Missing #include '{rel}' referenced by {resolved}")
            dfs(target, is_root=False)

        visiting.remove(resolved)
        visited.add(resolved)
        if not is_root:
            ordered.append(resolved)

    dfs(entry_file, is_root=True)
    return ordered


def strip_header_boilerplate(text: str) -> str:
    """Remove #include lines and outer __OB_MAAT_*__ include guard from a .mqh file."""
    lines = text.splitlines()
    guard_name: str | None = None
    guard_start_idx: int | None = None
    guard_define_idx: int | None = None
    guard_end_idx: int | None = None

    for i, line in enumerate(lines):
        if guard_name is None:
            m = IFNDEF_RE.match(line)
            if m:
                guard_name = m.group(1)
                guard_start_idx = i
                continue
        elif guard_define_idx is None:
            m = DEFINE_GUARD_RE.match(line)
            if m and m.group(1) == guard_name:
                guard_define_idx = i
                break

    if guard_start_idx is not None and guard_define_idx is not None:
        for j in range(len(lines) - 1, guard_define_idx, -1):
            if ENDIF_RE.match(lines[j]):
                guard_end_idx = j
                break

    out: list[str] = []
    for i, line in enumerate(lines):
        if i in (guard_start_idx, guard_define_idx, guard_end_idx):
            continue
        if INCLUDE_RE.match(line):
            continue
        out.append(line)

    # Trim leading/trailing blank lines
    while out and not out[0].strip():
        out.pop(0)
    while out and not out[-1].strip():
        out.pop()
    return "\n".join(out)


def bundle_mq5(entry_path: Path, output_path: Path, repo_root: Path) -> tuple[int, int]:
    """Bundle entry_path and all its .mqh includes into output_path."""
    entry_text = entry_path.read_text(encoding="utf-8-sig")
    entry_lines = entry_text.splitlines()

    if not any(INCLUDE_RE.match(line) for line in entry_lines):
        raise RuntimeError(
            f"{entry_path} has no #include directives (it may already be bundled)."
        )

    mqh_order = resolve_include_order(entry_path, repo_root)

    # Build consolidated include block
    bundled_sections: list[str] = [
        "//+------------------------------------------------------------------+",
        f"//| BUNDLED MODULES ({len(mqh_order)} headers in topological order)             |",
        "//+------------------------------------------------------------------+",
        "",
    ]
    for mqh in mqh_order:
        rel_str = mqh.relative_to(repo_root).as_posix()
        cleaned = strip_header_boilerplate(mqh.read_text(encoding="utf-8-sig"))
        bundled_sections.append(f"//=== BEGIN BUNDLED: {rel_str} ===")
        bundled_sections.append(cleaned)
        bundled_sections.append(f"//=== END BUNDLED: {rel_str} ===")
        bundled_sections.append("")

    # Insert bundled block at the position of the first #include in entry_path,
    # and strip all #include lines (and their immediately preceding section comments if empty).
    out_lines: list[str] = []
    inserted = False
    for line in entry_lines:
        if INCLUDE_RE.match(line):
            if not inserted:
                out_lines.extend(bundled_sections)
                inserted = True
            continue
        out_lines.append(line)

    result_text = "\n".join(out_lines) + "\n"

    # Sanity check: zero #include lines left
    leftover = [l for l in result_text.splitlines() if INCLUDE_RE.match(l)]
    if leftover:
        raise RuntimeError(f"Unresolved #include lines remain: {leftover}")

    output_path.write_text(result_text, encoding="utf-8")
    return len(mqh_order), len(result_text.splitlines())


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Bundle OB-MAAT MQ5 into standalone file.")
    parser.add_argument(
        "--input",
        type=Path,
        default=repo_root / "OmniBrain_MAAT.mq5",
        help="Input modular .mq5 file",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=repo_root / "OmniBrain_MAAT.mq5",
        help="Output standalone .mq5 file",
    )
    args = parser.parse_args()

    num_headers, total_lines = bundle_mq5(args.input.resolve(), args.output.resolve(), repo_root)
    print(f"[bundle_mq5] Bundled {num_headers} headers into {args.output} ({total_lines} lines)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
