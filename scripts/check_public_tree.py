#!/usr/bin/env python3
"""Fail when the public repository contains non-public environment artifacts."""

from __future__ import annotations

import pathlib
import re
import sys


ROOT = pathlib.Path(__file__).resolve().parents[1]
TEXT_SUFFIXES = {
    "",
    ".example",
    ".json",
    ".md",
    ".py",
    ".sh",
    ".toml",
    ".txt",
    ".yaml",
    ".yml",
}
FORBIDDEN = {
    "private IPv4": re.compile(
        r"(?<![0-9])(?:10\.(?:[0-9]{1,3}\.){2}[0-9]{1,3}|"
        r"192\.168\.(?:[0-9]{1,3}\.)[0-9]{1,3}|"
        r"172\.(?:1[6-9]|2[0-9]|3[01])\.(?:[0-9]{1,3}\.)[0-9]{1,3})(?![0-9])"
    ),
    "Windows absolute path": re.compile(r"\b[A-Za-z]:[\\/]"),
    "internal mount path": re.compile(r"/(?:mnt|srv)/[A-Za-z0-9._-]+/"),
    "numbered activity marker": re.compile(
        r"\bactivity(?:[_ -]?)[0-9]{3}\b",
        re.IGNORECASE,
    ),
    "private path marker": re.compile(
        r"\bprivate(?:[_-][A-Za-z0-9]+)+\b",
        re.IGNORECASE,
    ),
    "credential artifact marker": re.compile(
        r"\b(?:access|credential|credentials|secret|secrets)[_-]"
        r"(?:file|files|data|config|configuration|backup)\b",
        re.IGNORECASE,
    ),
    "assigned secret": re.compile(
        r"(?i)\b(?:password|passwd|api[_-]?key|access[_-]?token|secret)\s*[:=]\s*[\"']?(?!<|\$\{|example|placeholder)[^\s\"']{8,}"
    ),
}
LINK = re.compile(r"\[[^]]*]\((?!https?://|mailto:|#)([^)#]+)(?:#[^)]+)?\)")


def load_forbidden_patterns() -> dict[str, re.Pattern[str]]:
    patterns = dict(FORBIDDEN)
    local_path = ROOT / ".check-patterns.local"
    if not local_path.is_file():
        return patterns

    for line_number, raw_line in enumerate(
        local_path.read_text(encoding="utf-8").splitlines(), start=1
    ):
        pattern = raw_line.strip()
        if not pattern or pattern.startswith("#"):
            continue
        patterns[f"local pattern line {line_number}"] = re.compile(
            pattern, re.IGNORECASE
        )
    return patterns


def iter_text_files() -> list[pathlib.Path]:
    result: list[pathlib.Path] = []
    for path in ROOT.rglob("*"):
        if not path.is_file() or ".git" in path.parts or ".venv" in path.parts:
            continue
        if path.suffix.lower() in TEXT_SUFFIXES or path.name in {"LICENSE", ".gitignore"}:
            result.append(path)
    return sorted(result)


def main() -> int:
    failures: list[str] = []
    files = iter_text_files()
    forbidden_patterns = load_forbidden_patterns()
    for path in files:
        relative = path.relative_to(ROOT)
        text = path.read_text(encoding="utf-8")
        for label, pattern in forbidden_patterns.items():
            for match in pattern.finditer(text):
                line = text.count("\n", 0, match.start()) + 1
                failures.append(f"{relative}:{line}: {label}")
        if path.suffix.lower() == ".md":
            for match in LINK.finditer(text):
                target = (path.parent / match.group(1)).resolve()
                if ROOT not in target.parents and target != ROOT:
                    failures.append(f"{relative}: link escapes repository: {match.group(1)}")
                elif not target.exists():
                    failures.append(f"{relative}: missing link target: {match.group(1)}")

    if failures:
        print("public-tree check failed:", file=sys.stderr)
        for failure in failures:
            print(f"- {failure}", file=sys.stderr)
        return 1

    print(f"public-tree check passed: files={len(files)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
