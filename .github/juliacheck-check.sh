#!/usr/bin/env bash
# JuliaCheck.jl evaluation runner (fail closed). Pinned env: .github/juliacheck/
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
one_sh="${root}/.github/juliacheck-one.sh"

if [[ ! -x "${one_sh}" ]]; then
    echo "juliacheck-check: missing worker script: ${one_sh}" >&2
    exit 1
fi

project="${JULIACHECK_PROJECT:-${root}/.github/juliacheck}"
if [[ ! -f "${project}/Project.toml" ]]; then
    echo "juliacheck-check: missing project: ${project}" >&2
    exit 1
fi

pin=""
if [[ -f "${project}/Manifest.toml" ]]; then
    pin="$(grep -A1 'name = "JuliaCheck"' "${project}/Manifest.toml" | grep 'version = ' | head -1 | sed 's/.*"\(.*\)".*/\1/')"
fi
if [[ -z "${pin}" ]]; then
    pin="$(tr -d '[:space:]' < "${root}/.github/juliacheck-rev" 2>/dev/null || true)"
fi
if [[ -z "${pin}" ]]; then
    echo "juliacheck-check: could not determine JuliaCheck version pin" >&2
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

echo "juliacheck-check: pin=${pin} files=${file_count} project=${project}"

"${juliacheck_julia[@]}" --startup-file=no --project="${project}" -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'

jobs="${JULIACHECK_JOBS:-1}"
if [[ ! "${jobs}" =~ ^[1-9][0-9]*$ ]]; then
    echo "juliacheck-check: invalid JULIACHECK_JOBS=${jobs}" >&2
    exit 1
fi
echo "juliacheck-check: jobs=${jobs}"

export JULIACHECK_PROJECT="${project}"
export JC_PARTIAL_DIR="${partial_dir}"
export JC_WORK="${work}"
export JC_JULIA_CMD="${JULIACHECK_JULIA:-julia +1.13}"

driver_rc=0
active=0
while IFS= read -r jl; do
    if (( active >= jobs )); then
        if ! wait -n; then
            driver_rc=1
            echo "juliacheck-check: parallel wait: a worker exited non-zero" >&2
        fi
        active=$((active - 1))
    fi
    bash "${one_sh}" "${jl}" &
    active=$((active + 1))
done < "${list_file}"

while (( active > 0 )); do
    if ! wait -n; then
        driver_rc=1
        echo "juliacheck-check: parallel wait: a worker exited non-zero" >&2
    fi
    active=$((active - 1))
done

export JULIACHECK_JSON_OUT="${json_out}"
export JULIACHECK_PARTIAL_DIR="${partial_dir}"
export JULIACHECK_PIN="${pin}"
export JULIACHECK_FILE_COUNT="${file_count}"
export JULIACHECK_LIST_FILE="${list_file}"
export JULIACHECK_RECORD_PY="${root}/.github/juliacheck-record-result.py"
export JC_WORK="${work}"

python_fail=0
if ! python3 - <<'PY'
import hashlib, json, os, sys
from collections import defaultdict
from pathlib import Path

list_file = Path(os.environ["JULIACHECK_LIST_FILE"])
partial_dir = Path(os.environ["JULIACHECK_PARTIAL_DIR"])
out_path = os.environ["JULIACHECK_JSON_OUT"]
pin = os.environ["JULIACHECK_PIN"]
file_count = int(os.environ["JULIACHECK_FILE_COUNT"])
record_py = Path(os.environ["JULIACHECK_RECORD_PY"])

violations = []
tool_errors = []
expected = [ln for ln in list_file.read_text(encoding="utf-8").splitlines() if ln.strip()]

for jl in expected:
    key = hashlib.sha256(jl.encode("utf-8")).hexdigest()
    partial = partial_dir / f"{key}.json"
    meta = partial_dir / f"{key}.toolmeta.json"
    log = Path(os.environ.get("JC_WORK", partial_dir.parent)) / "runs" / f"{key}.log"
    if meta.is_file():
        with meta.open(encoding="utf-8") as f:
            tool_errors.append(json.load(f))
        continue
    if not partial.is_file() or partial.stat().st_size == 0:
        tool_errors.append(
            {
                "file": jl,
                "exit_code": None,
                "reasons": ["missing_partial_after_workers"],
                "log_error_lines": [],
                "stderr_tail": "",
            }
        )
        continue
    try:
        chunk = json.loads(partial.read_text(encoding="utf-8"))
    except json.JSONDecodeError:
        tool_errors.append(
            {
                "file": jl,
                "exit_code": 0,
                "reasons": ["output_not_parseable_json"],
                "log_error_lines": [],
                "stderr_tail": "",
            }
        )
        continue
    if not isinstance(chunk, list):
        tool_errors.append(
            {
                "file": jl,
                "exit_code": 0,
                "reasons": ["output_not_json_array"],
                "log_error_lines": [],
                "stderr_tail": "",
            }
        )
        continue
    violations.extend(chunk)

tool_errors.sort(key=lambda m: m.get("file", ""))

if len(expected) != file_count:
    print("juliacheck-check: file list mismatch", file=sys.stderr)
    sys.exit(2)

partial_jsons = {
    p.name for p in partial_dir.glob("*.json") if not p.name.endswith(".toolmeta.json")
}
if len(partial_jsons) + len([t for t in tool_errors if "missing_partial" in ",".join(t.get("reasons", []))]) < len(expected):
    pass  # tool_errors already account for gaps

eval_mode = os.environ.get("JULIACHECK_EVAL_MODE", "per_file")
payload = {
    "juliacheck_pin": pin,
    "evaluation_mode": eval_mode,
    "single_process_completed": False,
    "files_checked": file_count,
    "violation_count": len(violations),
    "tool_error_count": len(tool_errors),
    "violations": violations,
    "tool_errors": tool_errors,
}
Path(out_path).write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

by_rule = defaultdict(list)
for v in violations:
    by_rule[v["rule_id"]].append(v)

summary_path = os.environ.get("GITHUB_STEP_SUMMARY")
if summary_path:
    lines = [
        "\n## JuliaCheck evaluation (patched)\n",
        f"- Mode: **{eval_mode}**\n",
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
        lines.append(f"\n### Remaining crashes / tool errors ({len(tool_errors)})\n")
        for te in tool_errors[:50]:
            fn = te.get("file", "?")
            rs = ",".join(te.get("reasons", []))
            lines.append(f"- `{fn}` {rs}\n")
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