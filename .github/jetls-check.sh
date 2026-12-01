#!/usr/bin/env bash
# Entry files for `jetls check` (hint+). JetLS follows top-level `include()`.
#
#   ./.github/jetls-check.sh
#   ./.github/jetls-check.sh --print-files   # print entry file list (optional)
#
# Julia for JETLS is selected by JETLS_JULIA (split on whitespace into argv, e.g.
# `julia +1.13`). The script prints `jetls version` and fails closed when JETLS's
# Julia major.minor differs from `.github/julia-ci-version`.
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "$root"
shopt -s nullglob

# JETLS follows top-level `include()` from each entry. `test/Project.toml`
# (workspace member) supplies Test and Aqua; `test/runic_env` is only spawned
# as a subprocess in `test_runic_invariance.jl` (not a `using`). Corpus samples
# under `test/corpus/` are intentionally bad fixtures and are not `include`d
# from `runtests.jl` (only checked by path).
files=(
    src/AgentRuleLint.jl
    test/runtests.jl
)

if ((${#files[@]} == 0)); then
    echo "jetls-check: no entry files matched" >&2
    exit 1
fi

print_files=false
jetls_args=()
for arg in "$@"; do
    if [[ "$arg" == "--print-files" ]]; then
        print_files=true
    else
        jetls_args+=("$arg")
    fi
done

if [[ "$print_files" == true ]]; then
    # Single line (space-separated) for GITHUB_OUTPUT in CI.
    printf '%s\n' "${files[*]}"
    exit 0
fi

if ! command -v jetls >/dev/null 2>&1; then
    echo "jetls-check: jetls not on PATH (install via Pkg.Apps or use CI jetls-check action)" >&2
    exit 1
fi

_ci_pin_file="${root}/.github/julia-ci-version"
if [[ ! -f "${_ci_pin_file}" ]]; then
    echo "jetls-check: missing CI Julia pin: ${_ci_pin_file}" >&2
    exit 1
fi
_ci_want="$(tr -d '[:space:]' < "${_ci_pin_file}")"
if [[ ! "${_ci_want}" =~ ^[0-9]+\.[0-9]+$ ]]; then
    echo "jetls-check: invalid major.minor in ${_ci_pin_file}: ${_ci_want}" >&2
    exit 1
fi

_jetls_julia_cmd=()
if [[ -n "${JETLS_JULIA:-}" ]]; then
    if [[ "${JETLS_JULIA}" == *$'\n'* || "${JETLS_JULIA}" == *$'\r'* ]]; then
        echo "jetls-check: JETLS_JULIA must not contain a newline" >&2
        exit 1
    fi
    read -r -a _jetls_julia_cmd <<< "${JETLS_JULIA}"
    if ((${#_jetls_julia_cmd[@]} == 0)); then
        echo "jetls-check: JETLS_JULIA is empty" >&2
        exit 1
    fi
    if ! command -v "${_jetls_julia_cmd[0]}" >/dev/null 2>&1; then
        echo "jetls-check: JETLS_JULIA command not found: ${_jetls_julia_cmd[*]}" >&2
        exit 1
    fi
fi

_jetls_env=()
if ((${#_jetls_julia_cmd[@]} > 0)); then
    _julia_apps_cmd=""
    if ! _julia_apps_cmd="$("${_jetls_julia_cmd[@]}" -e 'print(joinpath(Sys.BINDIR, "julia"))' 2>&1)"; then
        echo "jetls-check: failed to resolve Julia binary for JETLS_JULIA=${_jetls_julia_cmd[*]}" >&2
        echo "${_julia_apps_cmd}" >&2
        exit 1
    fi
    if [[ -z "${_julia_apps_cmd}" || ! -x "${_julia_apps_cmd}" ]]; then
        echo "jetls-check: JETLS_JULIA did not resolve an executable Julia: ${_julia_apps_cmd:-<empty>}" >&2
        exit 1
    fi
    _jetls_env=(JULIA_APPS_JULIA_CMD="${_julia_apps_cmd}")
fi

_run_jetls() {
    if ((${#_jetls_env[@]} > 0)); then
        env "${_jetls_env[@]}" jetls "$@"
    else
        jetls "$@"
    fi
}

_jetls_ver_line=""
if ! _jetls_ver_line="$(_run_jetls version 2>&1)"; then
    echo "jetls-check: jetls version failed" >&2
    echo "${_jetls_ver_line}" >&2
    exit 1
fi
printf '%s\n' "${_jetls_ver_line}"

_jetls_depot="${JULIA_DEPOT_PATH:-${HOME}/.julia}"
_jetls_manifest="${_jetls_depot}/environments/apps/JETLS/Manifest.toml"
if [[ -f "${_jetls_manifest}" ]]; then
    # The date tag does not name the analyzer. JETLSCore repo-rev does.
    _jetls_core="$(awk '
        /^\[\[deps\.JETLSCore\]\]$/ { section = "core"; next }
        /^\[\[/ { section = ""; next }
        section == "core" && $1 == "repo-rev" {
            gsub(/"/, "", $3)
            print $3
            exit
        }
    ' "${_jetls_manifest}")"
    if [[ -n "${_jetls_core}" ]]; then
        echo "jetls core ${_jetls_core}"
    else
        echo "jetls core <unknown: no JETLSCore repo-rev in manifest>"
    fi
else
    echo "jetls core <unknown: missing manifest at ${_jetls_manifest}>"
fi

_julia_major_minor=""
if [[ "${_jetls_ver_line}" =~ julia[[:space:]]+version[[:space:]]+([0-9]+)\.([0-9]+) ]]; then
    _julia_major_minor="${BASH_REMATCH[1]}.${BASH_REMATCH[2]}"
else
    echo "jetls-check: could not parse Julia version from jetls version output" >&2
    exit 1
fi

if [[ "${_julia_major_minor}" != "${_ci_want}" ]]; then
    echo "jetls-check: JETLS Julia ${_julia_major_minor} does not match CI baseline ${_ci_want} (from ${_ci_pin_file})" >&2
    echo "jetls-check: use JETLS_JULIA=\"julia +${_ci_want}\" so jetls analyzes with the CI Julia" >&2
    exit 1
fi

_log="$(mktemp)"
trap 'rm -f "${_log}"' EXIT
set +e
# Match aviatesk/JETLS.jl check@release: no `--threads=auto` (segfaults
# on Julia 1.13 in signature_analysis_worker; exit 139).
_run_jetls check --root=. --exit-severity=hint --show-severity=hint \
    ${jetls_args[@]+"${jetls_args[@]}"} \
    "${files[@]}" >"${_log}" 2>&1
_status=$?
set -e
cat "${_log}"
"${root}/.github/jetls-log-gate.sh" "${_log}"
exit "${_status}"
