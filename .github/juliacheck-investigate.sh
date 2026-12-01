#!/usr/bin/env bash
# Minimal JuliaCheck cases only (seven files). Writes minimal.tsv + investigation.json.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
record_py="${root}/.github/juliacheck-record-result.py"

: "${JULIACHECK_PROJECT:?}"
: "${JULIACHECK_INVEST_OUT:?}"
: "${JULIACHECK_INVEST_LABEL:?unpatched}"

pin_sh="${root}/.github/juliacheck-pin.sh"
if [[ -f "${JULIACHECK_PROJECT}/Project.toml" ]]; then
    pin="$("${pin_sh}" "${JULIACHECK_PROJECT}")"
else
    pin="$(tr -d '[:space:]' < "${root}/.github/juliacheck-rev" | sed 's/^v//')"
fi

juliacheck_julia=(julia +1.13)
if [[ -n "${JULIACHECK_JULIA:-}" ]]; then
    read -r -a juliacheck_julia <<< "${JULIACHECK_JULIA}"
fi

mkdir -p "${JULIACHECK_INVEST_OUT}"
cases_dir="${JULIACHECK_INVEST_OUT}/minimal-cases"
mkdir -p "${cases_dir}"
printf '%s\n' 'function setup!() end' > "${cases_dir}/def.jl"
printf '%s\n' 'setup!()' > "${cases_dir}/call.jl"
printf '%s\n' 'push!(a, 1)' > "${cases_dir}/witharg.jl"
printf '%s\n' 'function setup!(x) end' > "${cases_dir}/def_witharg.jl"
printf '%s\n' 'setup()' > "${cases_dir}/plain.jl"
printf '%s\n' 'setup!() = nothing' > "${cases_dir}/short_def.jl"
printf '%s\n' 'Base.empty!()' > "${cases_dir}/qualified.jl"

work="${JULIACHECK_INVEST_OUT}/work"
partial_dir="${work}/partials"
runs_dir="${work}/runs"
rm -rf "${work}"
mkdir -p "${partial_dir}" "${runs_dir}"

"${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" -e 'using Pkg; Pkg.instantiate()'

run_jc_on_file() {
    local jl="$1"
    local tag="$2"
    local log="${runs_dir}/${tag}.log"
    local partial="${partial_dir}/${tag}.json"
    local meta="${partial_dir}/${tag}.toolmeta.json"
    rm -f "${meta}" "${partial}"
    set +e
    "${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" \
        -m JuliaCheck --output json --outputfile "${partial}" -- "${jl}" >"${log}" 2>&1
    local ec=$?
    set -e
    set +e
    python3 "${record_py}" "${jl}" "${ec}" "${log}" "${partial}" "${meta}"
    local ok=$?
    set -e
    echo "${ec}"
    echo "${ok}"
    echo "${log}"
}

echo "juliacheck-investigate: label=${JULIACHECK_INVEST_LABEL} pin=${pin} (minimal cases only)"

minimal_tsv="${JULIACHECK_INVEST_OUT}/minimal.tsv"
echo -e "case\texit\tok\tcrashed\tfirst_error_line" >"${minimal_tsv}"

for stem in def call witharg def_witharg plain short_def qualified; do
    jl="${cases_dir}/${stem}.jl"
    mapfile -t _min_out < <(run_jc_on_file "${jl}" "minimal-${stem}")
    ec="${_min_out[0]}"
    ok="${_min_out[1]}"
    log="${_min_out[2]}"
    first=$(python3 - "${log}" <<'PY'
import pathlib, re, sys
text = pathlib.Path(sys.argv[1]).read_text(encoding="utf-8", errors="replace")
for pat in (r"BoundsError: attempt to access .* at index \[2\]",
            r"^ERROR:", r"^LoadError:", r">> Error:"):
    for line in text.splitlines():
        if re.search(pat, line):
            print(line.strip()[:300])
            raise SystemExit(0)
print("(none)")
PY
)
    crashed=$(grep -q 'BoundsError.*index \[2\]' "${log}" && echo yes || echo no)
    echo -e "${stem}.jl\t${ec}\t${ok}\t${crashed}\t${first}" >>"${minimal_tsv}"
    echo "minimal ${stem}.jl exit=${ec} ok=${ok} crashed=${crashed}"
done

crash_count=$(awk -F'\t' 'NR>1 && $4=="yes" {c++} END {print c+0}' "${minimal_tsv}")

export JULIACHECK_INVEST_OUT JULIACHECK_INVEST_LABEL pin="${pin}" crash_count="${crash_count}"
python3 - <<'PY'
import json, os
from pathlib import Path

out_dir = Path(os.environ["JULIACHECK_INVEST_OUT"])
label = os.environ["JULIACHECK_INVEST_LABEL"]
pin = os.environ["pin"]
crash_count = int(os.environ["crash_count"])

cases = []
for line in (out_dir / "minimal.tsv").read_text(encoding="utf-8").splitlines()[1:]:
    parts = line.split("\t", 4)
    if len(parts) != 5:
        continue
    cases.append(
        {
            "case": parts[0],
            "exit": int(parts[1]),
            "ok": int(parts[2]),
            "crashed": parts[3] == "yes",
            "first_error_line": parts[4],
        }
    )

report = {
    "label": label,
    "juliacheck_pin": pin,
    "scope": "minimal_only",
    "minimal_cases": cases,
    "crash_count": crash_count,
}
(out_dir / "investigation.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a", encoding="utf-8") as fh:
        fh.write(f"\n## JuliaCheck minimal cases ({label})\n\n")
        fh.write(f"Pin: `{pin}`\n\n")
        fh.write("| case | exit | ok | crashed | first error line |\n|---|---:|---:|---|---|\n")
        for row in cases:
            fh.write(
                f"| `{row['case']}` | {row['exit']} | {row['ok']} | "
                f"{'yes' if row['crashed'] else 'no'} | `{row['first_error_line']}` |\n"
            )
        fh.write(f"\nBoundsError crashes (minimal): **{crash_count}**\n")
PY

probe_log="${JULIACHECK_INVEST_OUT}/call-name-probe.txt"
echo "juliacheck-investigate: probing get_call_name_from_call_node (Base.empty!(), setup!())"
set +e
"${juliacheck_julia[@]}" --startup-file=no --project="${JULIACHECK_PROJECT}" \
    "${root}/.github/juliacheck-probe-call-name.jl" 'Base.empty!()' 'setup!()' \
    >"${probe_log}" 2>&1
probe_ec=$?
set -e
cat "${probe_log}"
if (( probe_ec != 0 )); then
    echo "juliacheck-investigate: call-name probe failed (exit=${probe_ec})" >&2
fi

export probe_log="${probe_log}"
python3 - <<'PY'
import json, os
from pathlib import Path

out_dir = Path(os.environ["JULIACHECK_INVEST_OUT"])
inv = json.loads((out_dir / "investigation.json").read_text(encoding="utf-8"))
probe = Path(os.environ["probe_log"]).read_text(encoding="utf-8", errors="replace")
inv["qualified_call_name_probe"] = probe.strip()
inv["refinement"] = (
    "Base.empty!() does not crash unpatched: qualified calls use a dot callee; "
    "get_call_name_from_call_node stringifies the first child (e.g. (. Base empty!)), "
    "which typically does not endswith('!'), so is_mutating_call does not reach children(node)[2]."
)
(out_dir / "investigation.json").write_text(json.dumps(inv, indent=2) + "\n", encoding="utf-8")
summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a", encoding="utf-8") as fh:
        fh.write("\n### `get_call_name_from_call_node` probe\n\n")
        fh.write("```text\n")
        fh.write(probe.strip() + "\n")
        fh.write("```\n")
PY

echo "juliacheck-investigate: wrote ${JULIACHECK_INVEST_OUT}/investigation.json (crashes=${crash_count})"