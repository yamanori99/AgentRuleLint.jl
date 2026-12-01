#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
cd "${root}"

: "${RUNNER_TEMP:?RUNNER_TEMP unset}"
: "${GITHUB_ENV:?GITHUB_ENV unset}"

echo "juliacheck-setup-patched: resolving JuliaCheck version from General pin"
pin="$(./.github/juliacheck-pin.sh "${root}/.github/juliacheck")"
echo "juliacheck-setup-patched: pin=${pin}"

tag="v${pin}"
patched_src="${RUNNER_TEMP}/JuliaCheck-patched"
patched_env="${RUNNER_TEMP}/jc-env-patched"

echo "juliacheck-setup-patched: removing prior trees at ${patched_src} and ${patched_env}"
rm -rf "${patched_src}" "${patched_env}"

echo "juliacheck-setup-patched: cloning ${tag} from tiobe/JuliaCheck.jl"
git clone --depth 1 --branch "${tag}" https://github.com/tiobe/JuliaCheck.jl.git "${patched_src}"

export JULIACHECK_ROOT="${patched_src}"
echo "juliacheck-setup-patched: applying local Properties.jl guard"
chmod +x .github/juliacheck-apply-patch.sh
./.github/juliacheck-apply-patch.sh

echo "juliacheck-setup-patched: copying base env to ${patched_env}"
cp -a .github/juliacheck "${patched_env}"

echo "juliacheck-setup-patched: Pkg.develop(path=${patched_src})"
julia +1.13 --startup-file=no --project="${patched_env}" -e "using Pkg; Pkg.develop(path=\"${patched_src}\"); Pkg.precompile()"

echo "juliacheck-setup-patched: recording JULIACHECK_PROJECT_PATCHED"
echo "JULIACHECK_PROJECT_PATCHED=${patched_env}" >> "${GITHUB_ENV}"
echo "juliacheck-setup-patched: done (project=${patched_env})"