#!/usr/bin/env python3
"""Print base-vs-head dogfood finding set differences (stdout). Fail closed on bad input."""
from __future__ import annotations

import json
import sys


def _die(msg: str, code: int = 1) -> None:
    print(f"dogfood_compare: {msg}", file=sys.stderr)
    raise SystemExit(code)


def _load_jsonl(path: str) -> list[dict]:
    recs: list[dict] = []
    try:
        with open(path, encoding="utf-8") as f:
            for i, line in enumerate(f, 1):
                if not line.strip():
                    continue
                try:
                    recs.append(json.loads(line))
                except json.JSONDecodeError as e:
                    _die(f"{path}:{i}: not JSON: {e}")
    except OSError as e:
        _die(f"cannot read {path}: {e}")
    if not recs:
        _die(f"{path}: empty")
    if recs[0].get("type") != "header":
        _die(f"{path}: first record is not a header")
    if recs[-1].get("type") != "summary":
        _die(f"{path}: last record is not a summary")
    return recs


def _active(recs: list[dict]) -> list[dict]:
    return [
        r
        for r in recs[1:-1]
        if r.get("type") == "diagnostic" and r.get("suppressed") is False
    ]


def _key(r: dict) -> tuple:
    return (
        r.get("rule_id"),
        r.get("path"),
        r.get("fingerprint") or r.get("anchor_line"),
        r.get("disposition"),
    )


def _line(r: dict) -> str:
    msg = r.get("message") or ""
    first = msg.splitlines()[0] if msg else ""
    return f"{r.get('path')}:{r.get('anchor_line')} {r.get('rule_id')} {first}".rstrip()


def main() -> None:
    if len(sys.argv) != 3:
        _die("usage: dogfood_compare_findings.py BASE_JSONL HEAD_JSONL", code=2)
    base_path, head_path = sys.argv[1], sys.argv[2]
    base_recs = _load_jsonl(base_path)
    head_recs = _load_jsonl(head_path)
    base_active = _active(base_recs)
    head_active = _active(head_recs)
    a = {_key(r): r for r in base_active}
    b = {_key(r): r for r in head_active}
    only_base = [a[k] for k in a if k not in b]
    only_head = [b[k] for k in b if k not in a]

    if not only_base and not only_head and len(base_active) == len(head_active):
        print(
            f"dogfood_compare: base and head linter active finding sets match "
            f"({len(base_active)} finding(s))"
        )
        return

    print(
        "dogfood_compare: base and head linter active finding sets differ "
        f"(base={len(base_active)}, head={len(head_active)})"
    )
    print(f"dogfood_compare: --- base linter findings ({len(base_active)}) ---")
    for r in base_active:
        print(f"dogfood_compare: base: {_line(r)}")
    print(f"dogfood_compare: --- head linter findings ({len(head_active)}) ---")
    for r in head_active:
        print(f"dogfood_compare: head: {_line(r)}")
    if only_base:
        print(f"dogfood_compare: --- only in base linter ({len(only_base)}) ---")
        for r in only_base:
            print(f"dogfood_compare: only-base: {_line(r)}")
    if only_head:
        print(f"dogfood_compare: --- only in head linter ({len(only_head)}) ---")
        for r in only_head:
            print(f"dogfood_compare: only-head: {_line(r)}")


if __name__ == "__main__":
    main()
