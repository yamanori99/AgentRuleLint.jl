#!/usr/bin/env bash
# JuliaCheck.jl evaluation runner (fail closed). Tool lives outside this repo's Project.toml.
#
#   JULIACHECK_ROOT=/path/to/JuliaCheck.jl ./.github/juliacheck-check.sh
#
# Julia is selected by JULIACHECK_JULIA (whitespace-split argv, default: julia +1.13).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"

pin_file="${root}/.github/juliacheck-rev"
if [[ ! -f "${pin_file}" ]]; then
    echo "juliacheck-check: missing pin file: ${pin_file}" >&2
    exit 1
fi
pin="$(tr -d '[:space:]' < "${pin_file}")"
if [[ -z "${pin}" ]]; then
    echo "juliacheck-check: empty pin in ${pin_file}" >&2
    exit 1
fi

if [[ -z "${JULIACHECK_ROOT:-}" ]]; then
    echo "juliacheck-check: JULIACHECK_ROOT must point at a JuliaCheck.jl checkout" >&2
    exit 1
fi
if [[ ! -f "${JULIACHECK_ROOT}/src/JuliaCheck.jl" ]]; then
    echo "juliacheck-check: not a JuliaCheck checkout: ${JULIACHECK_ROOT}" >&2
    exit 1
fi

juliacheck_julia=(julia +1.13)
if [[ -n "${JULIACHECK_JULIA:-}" ]]; then
    if [[ "${JULIACHECK_JULIA}" == *$'\n'* || "${JULIACHECK_JULIA}" == *$'\r'* ]]; then
        echo "juliacheck-check: JULIACHECK_JULIA must not contain a newline" >&2
        exit 1
    fi
    read -r -a juliacheck_julia <<< "${JULIACHECK_JULIA}"
fi
if ((${#juliacheck_julia[@]} == 0)); then
    echo "juliacheck-check: JULIACHECK_JULIA is empty" >&2
    exit 1
fi
if ! command -v "${juliacheck_julia[0]}" >/dev/null 2>&1; then
    echo "juliacheck-check: Julia command not found: ${juliacheck_julia[*]}" >&2
    exit 1
fi

work="${JULIACHECK_WORKDIR:-${RUNNER_TEMP:-/tmp}/juliacheck-work}"
mkdir -p "${work}"
list_file="${work}/files.txt"
json_out="${JULIACHECK_JSON_OUT:-${work}/juliacheck.json}"
partial_dir="${work}/partials"
rm -rf "${partial_dir}"
mkdir -p "${partial_dir}"

# src/ and test/, excluding intentionally bad corpus fixtures.
find src test -name '*.jl' ! -path 'test/corpus/*' | LC_ALL=C sort > "${list_file}"
file_count="$(wc -l < "${list_file}" | tr -d ' ')"
if (( file_count == 0 )); then
    echo "juliacheck-check: no .jl files matched" >&2
    exit 1
fi

echo "juliacheck-check: pin=${pin} files=${file_count}"

"${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_ROOT}" -e 'using Pkg; Pkg.instantiate()'

jc_main="${JULIACHECK_ROOT}/src/JuliaCheck.jl"
tool_errors="${work}/tool-errors.log"
: > "${tool_errors}"

jobs="${JULIACHECK_JOBS:-1}"
if [[ ! "${jobs}" =~ ^[1-9][0-9]*$ ]]; then
    echo "juliacheck-check: invalid JULIACHECK_JOBS=${jobs}" >&2
    exit 1
fi
echo "juliacheck-check: jobs=${jobs}"

export JC_MAIN="${jc_main}"
export JC_PARTIAL_DIR="${partial_dir}"
export JC_WORK="${work}"
export JC_TOOL_ERRORS="${tool_errors}"
export JC_PROJECT="${JULIACHECK_ROOT}"
export JC_JULIA_CMD="${JULIACHECK_JULIA:-julia +1.13}"

check_one_file() {
    local jl="${1:?}"
    local key partial log partial_err
    key="$(printf '%s' "${jl}" | sha256sum | awk '{print $1}')"
    partial="${JC_PARTIAL_DIR}/${key}.json"
    log="${JC_WORK}/runs/${key}.log"
    partial_err="${JC_PARTIAL_DIR}/${key}.toolerr"
    mkdir -p "${JC_WORK}/runs"
    read -r -a jc_julia <<< "${JC_JULIA_CMD}"
    rm -f "${partial_err}"
    if ! "${jc_julia[@]}" --startup-file=no --project="${JC_PROJECT}" \
        "${JC_MAIN}" --output json --outputfile "${partial}" -- "${jl}" >"${log}" 2>&1; then
        printf '%s\n' "${jl}" > "${partial_err}"
        : > "${partial}"
        return 0
    fi
    return 0
}
export -f check_one_file

while IFS= read -r jl; do
    printf '%s\0' "${jl}"
done < "${list_file}" | xargs -0 -P "${jobs}" -I{} bash -c 'check_one_file "$1"' _ {}

export JULIACHECK_JSON_OUT="${json_out}"
export JULIACHECK_PARTIAL_DIR="${partial_dir}"
export JULIACHECK_TOOL_ERRORS="${tool_errors}"
export JULIACHECK_PIN="${pin}"
export JULIACHECK_FILE_COUNT="${file_count}"

python3 - <<'PY'
import json, os, sys
from collections import defaultdict

partial_dir = os.environ["JULIACHECK_PARTIAL_DIR"]
out_path = os.environ["JULIACHECK_JSON_OUT"]
tool_errors_path = os.environ["JULIACHECK_TOOL_ERRORS"]
pin = os.environ["JULIACHECK_PIN"]
file_count = int(os.environ["JULIACHECK_FILE_COUNT"])

violations = []
for name in sorted(os.listdir(partial_dir)):
    if not name.endswith(".json"):
        continue
    path = os.path.join(partial_dir, name)
    if os.path.getsize(path) == 0:
        continue
    with open(path, encoding="utf-8") as f:
        chunk = json.load(f)
    if isinstance(chunk, list):
        violations.extend(chunk)

tool_errors = []
if os.path.isfile(tool_errors_path):
    with open(tool_errors_path, encoding="utf-8", errors="replace") as f:
        for line in f:
            line = line.strip()
            if line.startswith("TOOL_ERROR "):
                tool_errors.append(line[len("TOOL_ERROR ") :])
for name in os.listdir(partial_dir):
    if name.endswith(".toolerr"):
        path = os.path.join(partial_dir, name)
        with open(path, encoding="utf-8", errors="replace") as f:
            jl = f.read().strip()
        if jl:
            tool_errors.append(jl)
tool_errors.sort()

payload = {
    "juliacheck_pin": pin,
    "files_checked": file_count,
    "violation_count": len(violations),
    "tool_error_count": len(tool_errors),
    "violations": violations,
    "tool_errors": tool_errors,
}
with open(out_path, "w", encoding="utf-8") as f:
    json.dump(payload, f, indent=2)
    f.write("\n")

by_rule = defaultdict(list)
for v in violations:
    by_rule[v["rule_id"]].append(v)

summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
if summary_path:
    lines = [
        "## Conventions (JuliaCheck.jl)\n",
        f"- Pin: `{pin}`\n",
        f"- Files checked: {file_count}\n",
        f"- Violations: {len(violations)}\n",
        f"- Tool errors (per-file): {len(tool_errors)}\n",
        "\n### Counts by rule\n",
        "\n| rule_id | count |\n|---|---:|\n",
    ]
    for rid in sorted(by_rule, key=lambda k: (-len(by_rule[k]), k)):
        lines.append(f"| `{rid}` | {len(by_rule[rid])} |\n")
    lines.append("\n### Sample locations (first 5 per rule)\n")
    for rid in sorted(by_rule, key=lambda k: (-len(by_rule[k]), k)):
        lines.append(f"\n#### `{rid}`\n")
        for v in by_rule[rid][:5]:
            fn = v.get("filename", "")
            ls = v.get("line_start", "?")
            lines.append(f"- `{fn}:{ls}`\n")
    if tool_errors:
        lines.append("\n### Tool errors\n")
        for fe in tool_errors[:20]:
            lines.append(f"- `{fe}`\n")
        if len(tool_errors) > 20:
            lines.append(f"- … and {len(tool_errors) - 20} more (see log)\n")
    with open(summary_path, "a", encoding="utf-8") as f:
        f.writelines(lines)

if tool_errors or violations:
    sys.exit(1)
PY

echo "juliacheck-check: wrote ${json_out}"