#!/usr/bin/env bash
# Patched JuliaCheck: try single-process src+test, else per-file fallback (fail closed).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
record_py="${root}/.github/juliacheck-record-result.py"
check_sh="${root}/.github/juliacheck-check.sh"

: "${JULIACHECK_PROJECT:?juliacheck-eval-patched: JULIACHECK_PROJECT unset}"
json_out="${JULIACHECK_JSON_OUT:-${RUNNER_TEMP:-/tmp}/juliacheck.json}"
bulk_out="${RUNNER_TEMP:-/tmp}/jc-patched-bulk.json"
bulk_log="${RUNNER_TEMP:-/tmp}/jc-patched-bulk.log"
crash_report="${RUNNER_TEMP:-/tmp}/jc-patched-bulk-crash.json"

pin="$(grep -A1 'name = "JuliaCheck"' "${JULIACHECK_PROJECT}/Manifest.toml" | grep 'version = ' | head -1 | sed 's/.*"\(.*\)".*/\1/')"

juliacheck_julia=(julia +1.13)
if [[ -n "${JULIACHECK_JULIA:-}" ]]; then
    read -r -a juliacheck_julia <<< "${JULIACHECK_JULIA}"
fi

"${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()'

echo "juliacheck-eval-patched: trying single-process run (pin=${pin})"
start=$(date +%s)
set +e
"${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" \
    -m JuliaCheck --output json --outputfile "${bulk_out}" -- src test \
    >"${bulk_log}" 2>&1
bulk_ec=$?
set -e
end=$(date +%s)
bulk_elapsed=$((end - start))

set +e
python3 "${record_py}" "src+test" "${bulk_ec}" "${bulk_log}" "${bulk_out}" "${bulk_out}.toolmeta.json"
record_ec=$?
set -e
bulk_ok=0
if (( bulk_ec == 0 && record_ec == 0 )); then
    bulk_ok=1
fi

python3 - "${bulk_log}" "${bulk_ec}" "${bulk_elapsed}" "${crash_report}" <<'PY'
import json, pathlib, re, sys

log_path = pathlib.Path(sys.argv[1])
bulk_ec = int(sys.argv[2])
elapsed = int(sys.argv[3])
out_path = pathlib.Path(sys.argv[4])
text = log_path.read_text(encoding="utf-8", errors="replace") if log_path.is_file() else ""

last_file = ""
for line in text.splitlines():
    for pat in (
        r">> Processing file '([^']+)'",
        r"Processing file '([^']+)'",
    ):
        m = re.search(pat, line)
        if m:
            last_file = m.group(1)

stack = []
for line in text.splitlines():
    s = line.strip()
    if re.match(r"\[\s*\d+\]", s) and "@" in s and ".jl:" in s:
        stack.append(s[:400])
    if "BoundsError" in s or s.startswith("ERROR:") or s.startswith("LoadError:"):
        stack.append(s[:400])

payload = {
    "exit_code": bulk_ec,
    "elapsed_seconds": elapsed,
    "last_processing_file": last_file,
    "stack_excerpt": stack[-25:],
    "log_tail": text[-12000:] if len(text) > 12000 else text,
}
out_path.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")
PY

if (( bulk_ok == 1 )); then
    echo "juliacheck-eval-patched: single-process run succeeded in ${bulk_elapsed}s"
    export JULIACHECK_PIN="${pin}"
    export JULIACHECK_BULK_JSON="${bulk_out}"
    export JULIACHECK_JSON_OUT="${json_out}"
    export JULIACHECK_BULK_ELAPSED="${bulk_elapsed}"
    if ! python3 - <<'PY'
import json, os, subprocess, sys
from collections import defaultdict
from pathlib import Path

pin = os.environ["JULIACHECK_PIN"]
bulk = Path(os.environ["JULIACHECK_BULK_JSON"])
out = Path(os.environ["JULIACHECK_JSON_OUT"])
elapsed = int(os.environ["JULIACHECK_BULK_ELAPSED"])
violations = json.loads(bulk.read_text(encoding="utf-8"))
if not isinstance(violations, list):
    print("juliacheck-eval-patched: bulk output is not a JSON array", file=sys.stderr)
    sys.exit(2)

find_files = int(
    subprocess.check_output(
        ["bash", "-lc", r"find src test -name '*.jl' ! -path 'test/corpus/*' | wc -l"],
        text=True,
    ).strip()
)

payload = {
    "juliacheck_pin": pin,
    "evaluation_mode": "single_process",
    "single_process_completed": True,
    "single_process_elapsed_seconds": elapsed,
    "files_checked": find_files,
    "violation_count": len(violations),
    "tool_error_count": 0,
    "violations": violations,
    "tool_errors": [],
}
out.write_text(json.dumps(payload, indent=2) + "\n", encoding="utf-8")

by_rule = defaultdict(list)
for v in violations:
    by_rule[v["rule_id"]].append(v)

summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a", encoding="utf-8") as f:
        f.write("\n## JuliaCheck evaluation (patched)\n\n")
        f.write("- Mode: **single process** (`src` + `test` per README)\n")
        f.write(f"- Completed in one process: **yes** ({elapsed}s)\n")
        f.write(f"- Files in tree: {find_files}\n")
        f.write(f"- Violations: {len(violations)}\n")
        f.write("- Tool errors: 0\n\n")
        f.write("### Counts by rule\n\n")
        f.write("| rule_id | count |\n|---|---:|\n")
        for rid in sorted(by_rule, key=lambda k: (-len(by_rule[k]), k)):
            f.write(f"| `{rid}` | {len(by_rule[rid])} |\n")

if violations:
    sys.exit(1)
PY
    then
        echo "juliacheck-eval-patched: violations or merge error" >&2
        exit 1
    fi
    exit 0
fi

echo "juliacheck-eval-patched: single-process failed (exit=${bulk_ec}); per-file fallback" >&2
if [[ -n "${GITHUB_STEP_SUMMARY:-}" ]]; then
    last_file="$(python3 -c 'import json; print(json.load(open("'"${crash_report}"'"))["last_processing_file"] or "—")')"
    {
        echo ""
        echo "## JuliaCheck evaluation (patched)"
        echo ""
        echo "- Completed in one process: **no** (exit **${bulk_ec}**, ${bulk_elapsed}s)"
        echo "- Last file seen in log: \`${last_file}\`"
        echo "- Stack excerpt: artifact \`jc-patched-bulk-crash.json\`"
        echo "- **Per-file fallback** follows."
    } >> "${GITHUB_STEP_SUMMARY}"
fi

export JULIACHECK_PROJECT
export JULIACHECK_JSON_OUT="${json_out}"
export JULIACHECK_JULIA="${JULIACHECK_JULIA:-julia +1.13}"
export JULIACHECK_JOBS="${JULIACHECK_JOBS:-4}"
export JULIACHECK_EVAL_MODE=per_file_fallback
exec bash "${check_sh}"