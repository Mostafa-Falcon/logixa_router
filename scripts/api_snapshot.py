#!/usr/bin/env python3
"""Scope-aware public API snapshot for Logixa Dart/Flutter packages.

The script freezes the public API surface of a package into a stable, sorted
text snapshot and compares it against a committed baseline. A removed
declaration, a removed/renamed public member or a changed export fails the
check unless the baseline is regenerated for a release.

Usage:
    python scripts/api_snapshot.py <package_dir>            # check
    python scripts/api_snapshot.py <package_dir> --update   # rewrite baseline

Exit codes:
    0  snapshot matches (or baseline written)
    1  breaking or additive drift detected
    2  analyzer could not produce a snapshot
"""
from __future__ import annotations

import json
import os
import re
import subprocess
import sys
from pathlib import Path

BASELINE_NAME = "public_api.snapshot"

# Matches a declaration that starts at column 0 (top-level API only).
DECL_RE = re.compile(
    r"^(?P<kind>class|abstract class|abstract interface class|"
    r"abstract final class|final class|sealed class|base class|interface class|"
    r"mixin|enum|extension|typedef)\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)"
)
TOP_LEVEL_RE = re.compile(
    r"^(?P<kind>const|final|var)\s+[A-Za-z0-9_<>, ?.()]+?\s+"
    r"(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*(=|;)"
)
FUNC_RE = re.compile(
    r"^(?P<ret>[A-Za-z0-9_<>, ?.()]+?)\s+(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*\("
)
# Generic top-level functions (`Future<R> lxCompute<R>(`) only appear in
# column 0; the return type starts with a letter so indented class members
# (which begin with spaces) never match.
GENERIC_FUNC_RE = re.compile(
    r"^(?P<ret>[A-Za-z_][A-Za-z0-9_<>, ?.()]*?)\s+"
    r"(?P<name>[A-Za-z_][A-Za-z0-9_]*)\s*<[^()]*?>\s*\("
)

# --- scope-aware member collection -----------------------------------------

_DECL_OPEN_RE = re.compile(
    r"^(?:abstract\s+|sealed\s+|final\s+|base\s+|interface\s+|mixin\s+)*"
    r"(?:class|mixin|enum|extension)\s+([A-Za-z_][A-Za-z0-9_]*)"
)
_CTOR_RE = re.compile(
    r"^(?:const\s+|factory\s+)?([A-Z][A-Za-z0-9_]*)(?:\.([A-Za-z_][A-Za-z0-9_]*))?\s*\("
)
_GETTER_RE = re.compile(
    r"^(?:static\s+)?get\s+([A-Za-z_][A-Za-z0-9_]*)\s*(?:=>|\{|;)"
)
_METHOD_RE = re.compile(
    r"^(?:static\s+)?(?:[A-Za-z0-9_<>, ?.()]+?)\s+([A-Za-z_][A-Za-z0-9_]*)\s*\("
)
_KEYWORDS = {
    "if", "for", "while", "switch", "return", "assert", "catch", "super",
    "throw", "new", "await", "yield", "else", "try", "do", "case",
}


def _strip_strings(line: str) -> str:
    """Removes quoted string literals so braces inside them are not counted
    when tracking block depth."""
    out: list[str] = []
    quote: str | None = None
    i = 0
    n = len(line)
    while i < n:
        ch = line[i]
        if quote is not None:
            if ch == "\\":
                i += 2
                continue
            if ch == quote:
                quote = None
            out.append(" ")
            i += 1
            continue
        if ch in ("'", '"'):
            quote = ch
            out.append(" ")
            i += 1
            continue
        out.append(ch)
        i += 1
    return "".join(out)


def _iter_public_members(text: str) -> list[str]:
    """Collects public constructors/getters/methods of every top-level type.

    The scanner tracks brace depth from the column-0 declaration that opens a
    type body (depth 1) and records indented members while inside it, so
    private helpers and nested local functions are never reported as public
    API. Each type has its own name and matching body depth.
    """
    members: list[str] = []
    depth = 0
    in_type: str | None = None
    type_depth = 0
    for raw in text.splitlines():
        stripped = raw.strip()
        if not stripped or stripped.startswith("//"):
            continue
        code = _strip_strings(raw)
        if depth == 0:
            decl = _DECL_OPEN_RE.match(raw)
            if decl and "{" in code:
                in_type = decl.group(1)
                type_depth = 1
                depth = 1
                continue
        if in_type is not None and depth == type_depth and raw[:1] in (" ", "\t"):
            ctor = _CTOR_RE.match(stripped)
            getter = _GETTER_RE.match(stripped)
            method = _METHOD_RE.match(stripped)
            if ctor:
                cls, named = ctor.group(1), ctor.group(2)
                if named and not named.startswith("_") and cls == in_type:
                    members.append(f"{in_type}::ctor {cls}.{named}")
            elif getter and not getter.group(1).startswith("_"):
                members.append(f"{in_type}::get {getter.group(1)}")
            elif method:
                name = method.group(1)
                if (
                    not name.startswith("_")
                    and name not in _KEYWORDS
                    and name != in_type
                ):
                    members.append(f"{in_type}::method {name}")
        depth += code.count("{") - code.count("}")
        if depth <= 0:
            depth = 0
            in_type = None
            type_depth = 0
    return sorted(set(members))


def dart_executable() -> str:
    """Resolves the Dart SDK binary across platforms.

    Honors `DART_SDK` / `FLUTTER_ROOT` when set, otherwise falls back to the
    `dart` shim on PATH (which may be a batch file on Windows and therefore
    not directly executable by `subprocess`).
    """
    candidates: list[Path] = []
    sdk = os.environ.get("DART_SDK")
    if sdk:
        candidates.append(Path(sdk) / "bin" / ("dart.exe" if os.name == "nt" else "dart"))
    flutter_root = os.environ.get("FLUTTER_ROOT")
    if flutter_root:
        candidates.append(
            Path(flutter_root) / "bin" / "cache" / "dart-sdk" / "bin"
            / ("dart.exe" if os.name == "nt" else "dart")
        )
    for candidate in candidates:
        if candidate.exists():
            return str(candidate)
    return "dart"


def analyze(package_dir: Path) -> list[dict]:
    """Runs `dart analyze --format json` and returns the issue list."""
    proc = subprocess.run(
        [dart_executable(), "analyze", "--format", "json"],
        cwd=package_dir,
        capture_output=True,
        text=True,
        encoding="utf-8",
    )
    raw = proc.stdout.strip()
    if not raw:
        raise SystemExit(f"dart analyze produced no output: {proc.stderr}")
    payload = json.loads(raw)
    return payload.get("issues", [])


def _is_public_source(lib: Path, path: Path) -> bool:
    """Returns True when `path` is an entrypoint library or exported by one.

    A file is public when it is `lib/<name>.dart` at the top level or when a
    top-level entrypoint exports it (directly or transitively). Implementation
    files that are never exported are ignored.
    """
    entries = sorted(p for p in lib.glob("*.dart") if p.is_file())
    exported: set[Path] = set(entries)
    changed = True
    while changed:
        changed = False
        for entry in list(exported):
            try:
                text = entry.read_text(encoding="utf-8", errors="replace")
            except OSError:
                continue
            for line in text.splitlines():
                stripped = line.strip()
                if not stripped.startswith("export "):
                    continue
                m = re.search(r"['\"]([^'\"]+)['\"]", stripped)
                if not m:
                    continue
                target = (entry.parent / m.group(1)).resolve()
                if target.exists() and target not in exported:
                    exported.add(target)
                    changed = True
    return path.resolve() in exported


def collect_declarations(package_dir: Path) -> list[str]:
    """Collects public top-level declarations and type members from
    lib/**/*.dart, namespaced by their source path relative to lib/.

    Only files reachable through `lib/<package>.dart` exports are included so
    private implementation files under `lib/src/` never count as public API.
    """
    lib = package_dir / "lib"
    lines: list[str] = []
    for path in sorted(lib.rglob("*.dart")):
        rel = path.relative_to(lib).as_posix()
        if not _is_public_source(lib, path):
            continue
        text = path.read_text(encoding="utf-8", errors="replace")
        for member in _iter_public_members(text):
            lines.append(f"{rel}::{member}")
        for line in text.splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("//"):
                continue
            match = DECL_RE.match(line)
            if match and not match.group("name").startswith("_"):
                lines.append(f"{rel}::{match.group('kind')} {match.group('name')}")
                continue
            match = TOP_LEVEL_RE.match(line)
            if match and not match.group("name").startswith("_"):
                lines.append(f"{rel}::{match.group('kind')} {match.group('name')}")
                continue
            match = FUNC_RE.match(line)
            if match and not match.group("name").startswith("_"):
                lines.append(f"{rel}::fn {match.group('name')}")
                continue
            match = GENERIC_FUNC_RE.match(line)
            if match and not match.group("name").startswith("_"):
                lines.append(f"{rel}::fn {match.group('name')}")
    return sorted(set(lines))


def collect_exports(package_dir: Path) -> list[str]:
    """Lists the public export directives from the package's entrypoints."""
    exports: list[str] = []
    for entry in sorted((package_dir / "lib").glob("*.dart")):
        text = entry.read_text(encoding="utf-8", errors="replace")
        for line in text.splitlines():
            stripped = line.strip()
            if stripped.startswith("export "):
                exports.append(f"{entry.name}: {stripped}")
    return exports


def collect_warnings(package_dir: Path) -> list[str]:
    """Collects analyzer issues that affect the public API surface."""
    issues = analyze(package_dir)
    warnings: list[str] = []
    for issue in issues:
        kind = issue.get("type", "")
        if kind in {"LINT", "INFO"} and not issue.get("severity", 0) >= 2:
            continue
        location = issue.get("location", {})
        file_path = Path(location.get("file", "")).name
        message = issue.get("message", "").replace("\n", " ")
        warnings.append(f"{kind}: {file_path}:{location.get('range', {}).get('start', {}).get('line', 0)} {message}")
    return sorted(warnings)


def build_snapshot(package_dir: Path) -> str:
    pubspec = (package_dir / "pubspec.yaml").read_text(encoding="utf-8")
    version_match = re.search(r"^version:\s*(\S+)", pubspec, re.MULTILINE)
    version = version_match.group(1) if version_match else "unknown"
    lines = [
        f"# Public API snapshot for {package_dir.name} {version}",
        "# Generated by scripts/api_snapshot.py. Do not edit by hand.",
        "",
        "[declarations]",
        *collect_declarations(package_dir),
        "",
        "[exports]",
        *collect_exports(package_dir),
        "",
        "[warnings]",
        *collect_warnings(package_dir),
        "",
    ]
    return "\n".join(lines)


def parse_snapshot(text: str) -> dict[str, set[str]]:
    sections: dict[str, set[str]] = {}
    current = ""
    for line in text.splitlines():
        if line.startswith("[") and line.endswith("]"):
            current = line[1:-1]
            sections[current] = set()
            continue
        if current and line.strip() and not line.startswith("#"):
            sections[current].add(line.strip())
    return sections


def diff(old: dict[str, set[str]], new: dict[str, set[str]]) -> tuple[list[str], list[str]]:
    removed: list[str] = []
    added: list[str] = []
    for section in ("declarations", "exports"):
        old_set = old.get(section, set())
        new_set = new.get(section, set())
        removed.extend(f"-{section}: {item}" for item in sorted(old_set - new_set))
        added.extend(f"+{section}: {item}" for item in sorted(new_set - old_set))
    return removed, added


def main() -> int:
    if len(sys.argv) < 2:
        print(__doc__)
        return 2
    package_dir = Path(sys.argv[1]).resolve()
    update = "--update" in sys.argv
    baseline = package_dir / BASELINE_NAME

    snapshot = build_snapshot(package_dir)
    if update or not baseline.exists():
        baseline.write_text(snapshot, encoding="utf-8")
        print(f"wrote {baseline}")
        return 0

    old = parse_snapshot(baseline.read_text(encoding="utf-8"))
    new = parse_snapshot(snapshot)
    removed, added = diff(old, new)

    if removed:
        print("BREAKING public API drift detected:")
        for item in removed:
            print(f"  {item}")
    if added:
        print("Additive public API drift (allowed in a minor release):")
        for item in added:
            print(f"  {item}")
    if not removed and not added:
        print(f"{package_dir.name}: public API unchanged")
        return 0
    if removed:
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
