#!/usr/bin/env bash
# JuliaCheck.jl evaluation runner (fail closed). Tool lives outside this repo's Project.toml.
#
#   JULIACHECK_ROOT=/path/to/JuliaCheck.jl ./.github/juliacheck-check.sh
#
# Julia is selected by JULIACHECK_JULIA (whitespace-split argv, default: julia +1.13).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
one_sh="${root}/.github/juliacheck-one.sh"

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
if [[ ! -x "${one_sh}" ]]; then
    echo "juliacheck-check: missing worker script: ${one_sh}" >&2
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
export JC_PROJECT="${JULIACHECK_ROOT}"
export JC_JULIA_CMD="${JULIACHECK_JULIA:-julia +1.13}"

driver_rc=0
active=0
while IFS= read -r jl; do
    if (( active >= jobs )); then
        if ! wait -n; then
            driver_rc=1
            echo "juliacheck-check: parallel wait: a worker exited non-zero (unexpected)" >&2
        fi
        ((active--)) || true
    fi
    bash "${one_sh}" "${jl}" &
    ((active++)) || true
done < "${list_file}"

while (( active > 0 )); do
    if ! wait -n; then
        driver_rc=1
        echo "juliacheck-check: parallel wait: a worker exited non-zero (unexpected)" >&2
    fi
    ((active--)) || true
done

if (( driver_rc != 0 )); then
    echo "juliacheck-check: parallel driver exit=${driver_rc}" >&2
fi

export JULIACHECK_JSON_OUT="${json_out}"
export JULIACHECK_PARTIAL_DIR="${partial_dir}"
export JULIACHECK_TOOL_ERRORS="${tool_errors}"
export JULIACHECK_PIN="${pin}"
export JULIACHECK_FILE_COUNT="${file_count}"

python_fail=0
if ! python3 - <<'PY'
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
    if name.endswith(".toolmeta.json"):
        continue
    path = os.path.join(partial_dir, name)
    if os.path.getsize(path) == 0:
        continue
    with open(path, encoding="utf-8") as f:
        chunk = json.load(f)
    if isinstance(chunk, list):
        violations.extend(chunk)

tool_errors = []
for name in sorted(os.listdir(partial_dir)):
    if not name.endswith(".toolmeta.json"):
        continue
    path = os.path.join(partial_dir, name)
    with open(path, encoding="utf-8") as f:
        meta = json.load(f)
    tool_errors.append(meta)
tool_errors.sort(key=lambda m: m.get("file", ""))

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
        lines.append("\n### Tool errors (file, exit code)\n")
        for te in tool_errors[:50]:
            fn = te.get("file", "?")
            ec = te.get("exit_code", "?")
            lines.append(f"- `{fn}` exit={ec}\n")
        if len(tool_errors) > 50:
            lines.append(f"- … and {len(tool_errors) - 50} more (see JSON artifact)\n")
    with open(summary_path, "a", encoding="utf-8") as f:
        f.writelines(lines)

if tool_errors or violations:
    sys.exit(1)
PY
then
    python_fail=$?
    echo "juliacheck-check: python merge exit=${python_fail}" >&2
fi

echo "juliacheck-check: wrote ${json_out}"

if (( python_fail != 0 )); then
    exit 1
fi
if (( driver_rc != 0 )); then
    exit 1
fi