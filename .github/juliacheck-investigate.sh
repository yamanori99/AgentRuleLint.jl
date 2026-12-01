#!/usr/bin/env bash
# JuliaCheck crash investigation for CI (per-file tool errors recorded; summary + JSON).
#
#   JULIACHECK_PROJECT=... JULIACHECK_INVEST_OUT=... JULIACHECK_INVEST_LABEL=unpatched \
#     ./.github/juliacheck-investigate.sh
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
one_sh="${root}/.github/juliacheck-one.sh"
record_py="${root}/.github/juliacheck-record-result.py"

: "${JULIACHECK_PROJECT:?}"
: "${JULIACHECK_INVEST_OUT:?}"
: "${JULIACHECK_INVEST_LABEL:?unpatched}"

pin="$(grep -A1 'name = "JuliaCheck"' "${JULIACHECK_PROJECT}/Manifest.toml" 2>/dev/null | grep 'version = ' | head -1 | sed 's/.*"\(.*\)".*/\1/' || true)"
if [[ -z "${pin}" ]]; then
    pin="$(tr -d '[:space:]' < "${root}/.github/juliacheck-rev")"
fi
jobs="${JULIACHECK_JOBS:-4}"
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
  echo "${meta}"
}

export JC_PARTIAL_DIR="${partial_dir}"
export JC_WORK="${work}"
export JULIACHECK_PROJECT="${JULIACHECK_PROJECT}"
export JC_JULIA_CMD="${JULIACHECK_JULIA:-julia +1.13}"

echo "juliacheck-investigate: label=${JULIACHECK_INVEST_LABEL} pin=${pin}"

minimal_tsv="${JULIACHECK_INVEST_OUT}/minimal.tsv"
echo -e "case\texit\tok\tcrashed\tfirst_error_line" >"${minimal_tsv}"
for stem in def call witharg def_witharg plain short_def qualified; do
    jl="${cases_dir}/${stem}.jl"
    mapfile -t _min_out < <(run_jc_on_file "${jl}" "minimal-${stem}")
    ec="${_min_out[0]}"
    ok="${_min_out[1]}"
    log="${_min_out[2]}"
    meta="${_min_out[3]:-}"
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

list_file="${work}/files.txt"
find src test -name '*.jl' ! -path 'test/corpus/*' | LC_ALL=C sort >"${list_file}"

driver_rc=0
active=0
while IFS= read -r jl; do
    if (( active >= jobs )); then
        if ! wait -n; then
            driver_rc=1
        fi
        active=$((active - 1))
    fi
    bash "${one_sh}" "${jl}" &
    active=$((active + 1))
done < "${list_file}"

while (( active > 0 )); do
    if ! wait -n; then
        driver_rc=1
    fi
    active=$((active - 1))
done

if (( driver_rc != 0 )); then
    echo "juliacheck-investigate: one or more per-file workers failed (tool errors expected on crash)" >&2
fi

export JULIACHECK_INVEST_OUT JULIACHECK_INVEST_LABEL
export pin="${pin}" list_file="${list_file}" runs_dir="${runs_dir}" partial_dir="${partial_dir}" work="${work}"
python3 - <<'PY'
import hashlib, json, os, re
from collections import Counter, defaultdict
from pathlib import Path

out_dir = Path(os.environ["JULIACHECK_INVEST_OUT"])
label = os.environ["JULIACHECK_INVEST_LABEL"]
pin = os.environ["pin"]
work = Path(os.environ["work"])
runs = Path(os.environ["runs_dir"])
partials = Path(os.environ["partial_dir"])
list_file = Path(os.environ["list_file"])
pattern = re.compile(r"[A-Za-z_][A-Za-z0-9_]*!\(\)")

def analyze_log(text: str, exit_code: int, tool_reasons: list[str]) -> dict:
    crashed = bool(re.search(r"BoundsError: attempt to access .* at index \[2\]", text))
    error_type = ""
    first_error = ""
    for line in text.splitlines():
        if "BoundsError" in line:
            error_type = "BoundsError"
            first_error = line.strip()
            break
        if line.strip().startswith("ERROR:") and not error_type:
            error_type = "ERROR"
            first_error = line.strip()[:300]
        if line.strip().startswith("LoadError:") and not error_type:
            error_type = "LoadError"
            first_error = line.strip()[:300]
    if tool_reasons and not error_type:
        error_type = "tool_error"
    top_frame = ""
    for line in text.splitlines():
        m = re.search(r"@\s+\S+\s+(.+?\.jl:\d+)", line)
        if m:
            top_frame = m.group(1).strip()
            break
    return {
        "crashed": crashed,
        "error_type": error_type or ("ok" if exit_code == 0 and not tool_reasons else "nonzero"),
        "first_error_line": first_error,
        "top_frame": top_frame,
    }

per_file = []
for jl_s in list_file.read_text(encoding="utf-8").splitlines():
    if not jl_s.strip():
        continue
    p = Path(jl_s)
    key = hashlib.sha256(jl_s.encode("utf-8")).hexdigest()
    log = runs / f"{key}.log"
    meta_path = partials / f"{key}.toolmeta.json"
    partial_path = partials / f"{key}.json"
    exit_code = 0
    tool_reasons: list[str] = []
    log_text = ""
    if log.is_file():
        log_text = log.read_text(encoding="utf-8", errors="replace")
    if meta_path.is_file():
        meta = json.loads(meta_path.read_text(encoding="utf-8"))
        exit_code = int(meta.get("exit_code", 0) or 0)
        tool_reasons = list(meta.get("reasons", []))
    src = p.read_text(encoding="utf-8", errors="replace")
    pat = bool(pattern.search(src))
    pat_lines = [i + 1 for i, ln in enumerate(src.splitlines()) if pattern.search(ln)]
    info = analyze_log(log_text, exit_code, tool_reasons)
    per_file.append(
        {
            "file": jl_s,
            "exit_code": exit_code,
            "tool_reasons": tool_reasons,
            "has_valid_output": partial_path.is_file() and partial_path.stat().st_size > 0,
            **info,
            "pattern_match": pat,
            "pattern_lines": pat_lines[:20],
        }
    )

disagreements = []
for row in per_file:
    if row["crashed"] and not row["pattern_match"]:
        disagreements.append({"kind": "crash_without_pattern", **row})
    if row["pattern_match"] and not row["crashed"]:
        disagreements.append({"kind": "pattern_without_crash", **row})

crash_rows = [r for r in per_file if r["crashed"]]
by_type = Counter((r["error_type"], r["top_frame"]) for r in crash_rows)

report = {
    "label": label,
    "juliacheck_pin": pin,
    "minimal_tsv": str(out_dir / "minimal.tsv"),
    "per_file": per_file,
    "disagreements": disagreements,
    "crash_count": len(crash_rows),
    "crash_by_type_frame": [
        {"error_type": t, "top_frame": f, "count": c}
        for (t, f), c in sorted(by_type.items(), key=lambda x: -x[1])
    ],
}
(out_dir / "investigation.json").write_text(json.dumps(report, indent=2) + "\n", encoding="utf-8")

summary = os.environ.get("GITHUB_STEP_SUMMARY")
if summary:
    with open(summary, "a", encoding="utf-8") as fh:
        fh.write(f"\n## JuliaCheck investigation ({label})\n\n")
        fh.write(f"Pin: `{pin}`\n\n")
        fh.write("### Minimal cases\n\n")
        fh.write("| case | exit | ok | crashed | first error line |\n|---|---:|---:|---|---|\n")
        for line in (out_dir / "minimal.tsv").read_text(encoding="utf-8").splitlines()[1:]:
            parts = line.split("\t", 4)
            if len(parts) == 5:
                fh.write(f"| `{parts[0]}` | {parts[1]} | {parts[2]} | {parts[3]} | `{parts[4]}` |\n")
        fh.write("\n### Per-file crash cross-check\n\n")
        fh.write(f"- Files scanned: {len(per_file)}\n")
        fh.write(f"- Crashes: {len(crash_rows)}\n")
        fh.write(f"- Disagreements: {len(disagreements)}\n\n")
        if disagreements:
            fh.write("| kind | file | exit | pattern_lines |\n|---|---|---:|---|\n")
            for d in disagreements[:80]:
                pl = ",".join(str(x) for x in d.get("pattern_lines", [])[:5])
                fh.write(
                    f"| {d['kind']} | `{d['file']}` | {d['exit_code']} | {pl or '—'} |\n"
                )
            if len(disagreements) > 80:
                fh.write(f"\n… and {len(disagreements) - 80} more (see artifact).\n")
        fh.write("\n### Crash count by error type and top frame\n\n")
        fh.write("| error_type | top_frame | count |\n|---|---|---:|\n")
        for row in report["crash_by_type_frame"][:40]:
            fh.write(
                f"| {row['error_type']} | `{row['top_frame'] or '—'}` | {row['count']} |\n"
            )
PY

echo "juliacheck-investigate: wrote ${JULIACHECK_INVEST_OUT}/investigation.json"