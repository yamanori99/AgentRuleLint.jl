#!/usr/bin/env bash
# Apply local is_mutating_call guard in a JuliaCheck checkout only (never this repo).
set -euo pipefail

: "${JULIACHECK_ROOT:?JULIACHECK_ROOT unset}"
props="${JULIACHECK_ROOT}/src/Properties.jl"
if [[ ! -f "${props}" ]]; then
    echo "juliacheck-apply-patch: missing ${props}" >&2
    exit 1
fi

python3 - "${props}" <<'PY'
import pathlib, sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
needle = (
    "            _call_name_has_exclamation(node) &&\n"
    '            kind(children(node)[2]) == K"Identifier"'
)
repl = (
    "            _call_name_has_exclamation(node) &&\n"
    "            length(children(node)) >= 2 &&\n"
    '            kind(children(node)[2]) == K"Identifier"'
)
if needle not in text:
    print("juliacheck-apply-patch: anchor not found in Properties.jl", file=sys.stderr)
    sys.exit(1)
path.write_text(text.replace(needle, repl, 1), encoding="utf-8")
print("juliacheck-apply-patch: applied")
PY

echo "juliacheck-apply-patch: diff (Properties.jl):"
git -C "${JULIACHECK_ROOT}" diff src/Properties.jl