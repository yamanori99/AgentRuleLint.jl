#!/usr/bin/env python3
"""Classify one JuliaCheck per-file run (stdout/stderr log + JSON partial)."""
from __future__ import annotations

import json
import pathlib
import re
import sys

CANNOT_READ = re.compile(r">> Error: cannot read .+ as a file\.", re.I)


def log_error_lines(text: str) -> list[str]:
    found: list[str] = []
    for line in text.splitlines():
        stripped = line.strip()
        if CANNOT_READ.search(stripped):
            found.append(stripped[:500])
            continue
        if "Error:" in stripped:
            found.append(stripped[:500])
    return found


def classify_file(
    jl: str,
    rc: int,
    log_path: pathlib.Path,
    partial_path: pathlib.Path,
) -> tuple[list[str], str]:
    text = log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""
    reasons: list[str] = []
    if rc != 0:
        reasons.append(f"juliacheck_exit={rc}")
    log_errs = log_error_lines(text)
    if log_errs:
        reasons.append("log_error_lines")
    if not partial_path.is_file() or partial_path.stat().st_size == 0:
        reasons.append("missing_or_empty_output")
    else:
        try:
            chunk = json.loads(partial_path.read_text(encoding="utf-8"))
        except json.JSONDecodeError:
            reasons.append("output_not_parseable_json")
        else:
            if not isinstance(chunk, list):
                reasons.append("output_not_json_array")
    stderr_tail = text[-8000:] if len(text) > 8000 else text
    return reasons, stderr_tail


def main() -> int:
    if len(sys.argv) != 6:
        print("usage: juliacheck-record-result.py JL RC LOG PARTIAL META", file=sys.stderr)
        return 2
    jl, rc_s, log_p, partial_p, meta_p = sys.argv[1:6]
    rc = int(rc_s)
    log_path = pathlib.Path(log_p)
    partial_path = pathlib.Path(partial_p)
    meta_path = pathlib.Path(meta_p)

    reasons, stderr_tail = classify_file(jl, rc, log_path, partial_path)
    log_errs = log_error_lines(
        log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""
    )

    if reasons:
        if partial_path.is_file() and partial_path.stat().st_size == 0:
            partial_path.unlink(missing_ok=True)
        payload = {
            "file": jl,
            "exit_code": rc,
            "reasons": reasons,
            "log_error_lines": log_errs[:20],
            "stderr_tail": stderr_tail,
        }
        meta_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
        return 1
    meta_path.unlink(missing_ok=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())