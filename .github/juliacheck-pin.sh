#!/usr/bin/env bash
# Print JuliaCheck version from a Manifest.toml ([[deps.JuliaCheck]] block).
set -euo pipefail
manifest="${1:?manifest path required}"
if [[ ! -f "${manifest}" ]]; then
    echo "juliacheck-pin: missing manifest: ${manifest}" >&2
    exit 1
fi
awk '
/^\[\[deps\.JuliaCheck\]\]/ { inblock = 1; next }
/^\[\[/ { if (inblock) exit; inblock = 0 }
inblock && /^version = / {
    gsub(/^version = "/, "", $0)
    gsub(/"$/, "", $0)
    print $0
    exit
}
' "${manifest}"