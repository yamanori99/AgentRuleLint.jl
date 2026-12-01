#!/usr/bin/env bash
# Check one Julia file with JuliaCheck (called from juliacheck-check.sh / investigate).
set -euo pipefail

jl="${1:?juliacheck-one: missing file argument}"
: "${JULIACHECK_PROJECT:?juliacheck-one: JULIACHECK_PROJECT unset}"
: "${JC_PARTIAL_DIR:?}"
: "${JC_WORK:?}"
: "${JC_JULIA_CMD:?}"

record_py="$(cd "$(dirname "$0")" && pwd)/juliacheck-record-result.py"
if [[ ! -f "${record_py}" ]]; then
    echo "juliacheck-one: missing ${record_py}" >&2
    exit 1
fi

key="$(printf '%s' "${jl}" | sha256sum | awk '{print $1}')"
partial="${JC_PARTIAL_DIR}/${key}.json"
log="${JC_WORK}/runs/${key}.log"
meta="${JC_PARTIAL_DIR}/${key}.toolmeta.json"
mkdir -p "${JC_WORK}/runs"

read -r -a jc_julia <<< "${JC_JULIA_CMD}"
rm -f "${meta}" "${partial}"

set +e
"${jc_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" \
    -m JuliaCheck --output json --outputfile "${partial}" -- "${jl}" >"${log}" 2>&1
rc=$?
set -e

if ! python3 "${record_py}" "${jl}" "${rc}" "${log}" "${partial}" "${meta}"; then
    echo "juliacheck-check: TOOL_ERROR file=${jl} (see ${meta})" >&2
    if [[ -s "${log}" ]]; then
        echo "juliacheck-check: log tail for ${jl}:" >&2
        tail -n 40 "${log}" >&2
    fi
    exit 1
fi

exit 0