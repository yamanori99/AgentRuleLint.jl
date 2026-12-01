#!/usr/bin/env bash
# Check one Julia file with JuliaCheck (called from juliacheck-check.sh).
set -uo pipefail

jl="${1:?juliacheck-one: missing file argument}"
: "${JC_MAIN:?}"
: "${JC_PROJECT:?}"
: "${JC_PARTIAL_DIR:?}"
: "${JC_WORK:?}"
: "${JC_JULIA_CMD:?}"

key="$(printf '%s' "${jl}" | sha256sum | awk '{print $1}')"
partial="${JC_PARTIAL_DIR}/${key}.json"
log="${JC_WORK}/runs/${key}.log"
meta="${JC_PARTIAL_DIR}/${key}.toolmeta.json"
mkdir -p "${JC_WORK}/runs"

read -r -a jc_julia <<< "${JC_JULIA_CMD}"
rm -f "${meta}"

set +e
"${jc_julia[@]}" --startup-file=no --project="${JC_PROJECT}" \
    "${JC_MAIN}" --output json --outputfile "${partial}" -- "${jl}" >"${log}" 2>&1
rc=$?
set -e

if (( rc != 0 )); then
    : > "${partial}"
    tail -n 80 "${log}" > "${log}.tail" || true
    python3 - "${jl}" "${rc}" "${log}" "${meta}" <<'PY'
import json, pathlib, sys

jl, rc_s, log_path, meta_path = sys.argv[1:5]
log = pathlib.Path(log_path)
text = log.read_text(encoding="utf-8", errors="replace") if log.is_file() else ""
stderr_tail = text[-8000:] if len(text) > 8000 else text
payload = {
    "file": jl,
    "exit_code": int(rc_s),
    "stderr_tail": stderr_tail,
}
pathlib.Path(meta_path).write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
PY
    echo "juliacheck-check: TOOL_ERROR file=${jl} exit=${rc}" >&2
    if [[ -s "${log}" ]]; then
        echo "juliacheck-check: stderr tail for ${jl}:" >&2
        tail -n 40 "${log}" >&2 || true
    fi
fi

# Wrapper must not fail the parallel driver; parent aggregates and fails closed.
exit 0