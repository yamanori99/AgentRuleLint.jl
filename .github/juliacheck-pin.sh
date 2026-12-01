#!/usr/bin/env bash
# Print pinned JuliaCheck version from an activated project (Pkg.dependencies).
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
project="${1:-${root}/.github/juliacheck}"

if [[ ! -f "${project}/Project.toml" ]]; then
    echo "juliacheck-pin: missing project: ${project}" >&2
    exit 1
fi

julia_cmd=(julia +1.13)
if [[ -n "${JULIACHECK_JULIA:-}" ]]; then
    read -r -a julia_cmd <<< "${JULIACHECK_JULIA}"
fi

echo "juliacheck-pin: reading JuliaCheck version from project=${project}" >&2
pin="$("${julia_cmd[@]}" --startup-file=no --project="${project}" -e '
using Pkg
const JULIACHECK_UUID = Base.UUID("7b5e9987-6321-4ad2-a98c-8fb2c158333b")
deps = Pkg.dependencies()
haskey(deps, JULIACHECK_UUID) || error("JuliaCheck UUID not found in active project")
v = string(deps[JULIACHECK_UUID].version)
isempty(strip(v)) && error("JuliaCheck version is empty")
print(v)
')"

if [[ -z "${pin}" ]]; then
    echo "juliacheck-pin: JuliaCheck version is empty after Pkg.dependencies()" >&2
    exit 1
fi

echo "${pin}"