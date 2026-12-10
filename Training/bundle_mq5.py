#!/usr/bin/env python3
"""
bundle_mq5.py - Consolidate OmniBrain_MAAT.mq5 and all Include/**/*.mqh
dependencies into a single standalone OmniBrain_MAAT.mq5 file.

Features:
- Supports both modular OmniBrain_MAAT.mq5 (with #include directives) and
  re-bundling an already-bundled OmniBrain_MAAT.mq5 from Include/**/*.mqh.
- Automatically archives the previous OmniBrain_MAAT.mq5 (and .ex5 if present)
  to Backups/ before overwriting (disable with --no-backup).
- Syncs `#property version` and header version-history notes from
  OB_MAAT_VERSION in Include/Core/Contracts.mqh.

Models/ remain external (loaded at runtime from MQL5/Files/Models or
Common/Files/Models and declared via #property tester_file).
Include/ remains intact for Tests/*.mq5.
"""

from __future__ import annotations

import argparse
import re
import shutil
from datetime import datetime
from pathlib import Path

INCLUDE_RE = re.compile(r'^\s*#include\s+"([^"]+)"\s*(?://.*)?$')
IFNDEF_RE = re.compile(r'^\s*#ifndef\s+(__OB_MAAT_[A-Z0-9_]+__)\s*$')
DEFINE_GUARD_RE = re.compile(r'^\s*#define\s+(__OB_MAAT_[A-Z0-9_]+__)\s*$')
ENDIF_RE = re.compile(r'^\s*#endif\b.*$')

BUNDLED_HEADER_RE = re.compile(r'^\s*//\|\s*BUNDLED MODULES\b')
BEGIN_BUNDLED_RE = re.compile(r'^\s*//===\s*BEGIN BUNDLED:\s*(.+?)\s*===\s*$')
END_BUNDLED_RE = re.compile(r'^\s*//===\s*END BUNDLED:\s*(.+?)\s*===\s*$')
OB_VERSION_RE = re.compile(r'#define\s+OB_MAAT_VERSION\s+"([^"]+)"')
PROP_VERSION_RE = re.compile(r'^(\s*#property\s+version\s+)"[^"]*"(.*)$')

VERSION_HISTORY_LINES = [
    "//|                                                                  |",
    "//| Version History:                                                 |",
    "//|   v1.6.0 (2026-12-10) - Per-asset EA builds: asset-locked         |",
    "//|                         OmniBrain_BTC v1.0.0 (core v1.6.0)        |",
    "//|   v1.5.0 (2026-12-10) - AI quality: probability calibration,     |",
    "//|                         confidence/edge-margin gate & model     |",
    "//|                         validation report (Brier/ECE/baseline)  |",
    "//|   v1.4.0 (2026-12-10) - Per-asset behavior profiles (BTC/XAU/XAG/|",
    "//|                         US30/USOIL), historical spread &         |",
    "//|                         deviation modes, training period &       |",
    "//|                         auto-Python launch, chart grid off       |",
    "//|   v1.3.0 (2026-12-10) - Per-asset/symbol ONNX model naming &     |",
    "//|                         fallback, auto-backup & version sync     |",
    "//|   v1.2.0 (2026-12-10) - Collapsible Dashboard, Adaptive Trailing |",
    "//|                         & Multi-Asset Profiles (BTC/XAU/IDX/FX)  |",
    "//|   v1.1.0 (2026-12-10) - Single-file .mq5 bundle & in-chart ONNX  |",
    "//|                         training + hot-reload                    |",
    "//|   v1.0.0 (2026-12-09) - Initial OB-MAAT institutional EA release |",
]


def read_contracts_version(repo_root: Path) -> str:
    """Read OB_MAAT_VERSION (e.g. '1.3.0') from Include/Core/Contracts.mqh."""
    contracts_path = repo_root / "Include" / "Core" / "Contracts.mqh"
    if not contracts_path.exists():
        return "1.0.0"
    text = contracts_path.read_text(encoding="utf-8-sig")
    m = OB_VERSION_RE.search(text)
    return m.group(1) if m else "1.0.0"


def to_mql5_property_version(semver: str) -> str:
    """Convert '1.3.0' -> '1.30' for MQL5 `#property version`."""
    parts = [p for p in semver.strip().split(".") if p.isdigit()]
    if len(parts) >= 3:
        major = int(parts[0])
        minor = int(parts[1])
        patch = int(parts[2])
        # Format as major.(minor*10 + patch) two-digit minor when minor<10 and patch<10
        if minor < 10 and patch < 10:
            return f"{major}.{minor}{patch}"
        return f"{major}.{minor:02d}"
    if len(parts) == 2:
        return f"{int(parts[0])}.{int(parts[1]):02d}"
    return "1.00"


def detect_existing_version(mq5_path: Path) -> str:
    """Detect semantic version from an existing .mq5 file for backup naming."""
    text = mq5_path.read_text(encoding="utf-8-sig")
    m = OB_VERSION_RE.search(text)
    if m:
        return m.group(1)
    for line in text.splitlines()[:30]:
        pm = re.match(r'^\s*#property\s+version\s+"([^"]+)"', line)
        if pm:
            return pm.group(1)
    return "prev"


def archive_previous_build(output_path: Path, backups_dir: Path) -> list[Path]:
    """Archive existing output .mq5 and matching .ex5 into Backups/ before overwriting."""
    archived: list[Path] = []
    if not output_path.exists():
        return archived

    backups_dir.mkdir(parents=True, exist_ok=True)
    prev_ver = detect_existing_version(output_path)
    stem = output_path.stem

    candidates = [output_path]
    ex5_path = output_path.with_suffix(".ex5")
    if ex5_path.exists():
        candidates.append(ex5_path)

    stamp = datetime.now().strftime("%Y%m%d_%H%M%S")
    for src in candidates:
        dst = backups_dir / f"{stem}_v{prev_ver}{src.suffix}"
        if dst.exists():
            dst = backups_dir / f"{stem}_v{prev_ver}_{stamp}{src.suffix}"
        shutil.copy2(src, dst)
        archived.append(dst)
    return archived


def resolve_include_order(root_files: list[Path], repo_root: Path) -> list[Path]:
    """Return all .mqh dependencies in DFS post-order (topological order)."""
    visited: set[Path] = set()
    visiting: set[Path] = set()
    ordered: list[Path] = []

    def dfs(current: Path) -> None:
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
            dfs(target)

        visiting.remove(resolved)
        visited.add(resolved)
        ordered.append(resolved)

    for root in root_files:
        dfs(root)
    return ordered


def extract_root_includes(entry_lines: list[str], entry_path: Path, repo_root: Path) -> tuple[list[Path], bool]:
    """Extract root .mqh paths from either #include lines or existing BEGIN BUNDLED markers."""
    direct_roots: list[Path] = []
    for line in entry_lines:
        m = INCLUDE_RE.match(line)
        if m:
            rel = m.group(1).replace("\\", "/")
            target = (entry_path.parent / rel).resolve()
            if not target.exists():
                target = (repo_root / rel).resolve()
            if not target.exists():
                raise FileNotFoundError(f"Missing #include '{rel}' referenced by {entry_path}")
            direct_roots.append(target)

    if direct_roots:
        return direct_roots, False

    bundled_roots: list[Path] = []
    for line in entry_lines:
        bm = BEGIN_BUNDLED_RE.match(line)
        if bm:
            rel = bm.group(1).replace("\\", "/")
            target = (repo_root / rel).resolve()
            if not target.exists():
                raise FileNotFoundError(f"Missing bundled header '{rel}' on disk")
            bundled_roots.append(target)

    if not bundled_roots:
        raise RuntimeError(
            f"{entry_path} has neither #include directives nor BUNDLED markers."
        )
    return bundled_roots, True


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

    while out and not out[0].strip():
        out.pop(0)
    while out and not out[-1].strip():
        out.pop()
    return "\n".join(out)


def update_entry_header(lines: list[str], prop_version: str) -> list[str]:
    """Ensure top banner includes version history and `#property version` matches Contracts.mqh."""
    updated: list[str] = []
    has_history = any("Version History:" in line for line in lines[:12])
    banner_closed = False

    for i, line in enumerate(lines):
        if not has_history and not banner_closed and i > 0 and line.strip() == "//+------------------------------------------------------------------+":
            updated.extend(VERSION_HISTORY_LINES)
            banner_closed = True

        pm = PROP_VERSION_RE.match(line)
        if pm:
            updated.append(f'{pm.group(1)}"{prop_version}"{pm.group(2)}')
            continue

        updated.append(line)
    return updated


def bundle_mq5(entry_path: Path, output_path: Path, repo_root: Path) -> tuple[int, int, str]:
    """Bundle entry_path and all its .mqh includes into output_path."""
    entry_text = entry_path.read_text(encoding="utf-8-sig")
    entry_lines = entry_text.splitlines()

    root_files, already_bundled = extract_root_includes(entry_lines, entry_path, repo_root)
    mqh_order = resolve_include_order(root_files, repo_root)

    ea_semver = read_contracts_version(repo_root)
    prop_version = to_mql5_property_version(ea_semver)

    bundled_sections: list[str] = [
        "//+------------------------------------------------------------------+",
        f"//| BUNDLED MODULES ({len(mqh_order)} headers in topological order)             |",
        f"//| EA Version: v{ea_semver} (#property version {prop_version})                     |",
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

    out_lines: list[str] = []
    if not already_bundled:
        inserted = False
        for line in entry_lines:
            if INCLUDE_RE.match(line):
                if not inserted:
                    out_lines.extend(bundled_sections)
                    inserted = True
                continue
            out_lines.append(line)
    else:
        # Replace existing BUNDLED MODULES block (from its top border through last END BUNDLED)
        bundle_start: int | None = None
        bundle_end: int | None = None
        for i, line in enumerate(entry_lines):
            if bundle_start is None and BUNDLED_HEADER_RE.match(line):
                bundle_start = i - 1 if i > 0 and entry_lines[i - 1].strip().startswith("//+---") else i
            if END_BUNDLED_RE.match(line):
                bundle_end = i

        if bundle_start is None or bundle_end is None or bundle_end < bundle_start:
            raise RuntimeError(f"Malformed BUNDLED MODULES block in {entry_path}")

        out_lines.extend(entry_lines[:bundle_start])
        out_lines.extend(bundled_sections)
        rest = entry_lines[bundle_end + 1 :]
        while rest and not rest[0].strip():
            rest.pop(0)
        out_lines.extend(rest)

    out_lines = update_entry_header(out_lines, prop_version)
    result_text = "\n".join(out_lines) + "\n"

    leftover = [l for l in result_text.splitlines() if INCLUDE_RE.match(l)]
    if leftover:
        raise RuntimeError(f"Unresolved #include lines remain: {leftover}")

    output_path.write_text(result_text, encoding="utf-8")
    return len(mqh_order), len(result_text.splitlines()), ea_semver


def main() -> int:
    repo_root = Path(__file__).resolve().parent.parent
    parser = argparse.ArgumentParser(description="Bundle OB-MAAT MQ5 into standalone file.")
    parser.add_argument(
        "--input",
        type=Path,
        default=repo_root / "OmniBrain_MAAT.mq5",
        help="Input modular or bundled .mq5 file",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=repo_root / "OmniBrain_MAAT.mq5",
        help="Output standalone .mq5 file",
    )
    parser.add_argument(
        "--backups-dir",
        type=Path,
        default=repo_root / "Backups",
        help="Directory for archiving previous .mq5/.ex5 builds",
    )
    parser.add_argument(
        "--no-backup",
        action="store_true",
        help="Skip archiving previous output build before overwriting",
    )
    args = parser.parse_args()

    input_path = args.input.resolve()
    output_path = args.output.resolve()

    if not args.no_backup:
        archived = archive_previous_build(output_path, args.backups_dir.resolve())
        for p in archived:
            print(f"[bundle_mq5] Archived previous build -> {p}")

    num_headers, total_lines, ea_semver = bundle_mq5(input_path, output_path, repo_root)
    print(
        f"[bundle_mq5] Bundled {num_headers} headers (v{ea_semver}) into {output_path} ({total_lines} lines)"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
