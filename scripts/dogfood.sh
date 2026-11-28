#!/usr/bin/env bash
# Run AgentRuleLint check --diff using the base-branch linter package (dogfood).
#
#   ./scripts/dogfood.sh [BASE_REF [OUTPUT_DIR [FORMATS]]]
#
# BASE_REF defaults to origin/main (CI: origin/${GITHUB_BASE_REF}).
# OUTPUT_DIR defaults to a fresh mktemp -d per run (never a fixed shared path).
# With two args only, arg2 is FORMATS unless it names an existing output directory.
# Human and json checks always run; extra formats are additive only.
#
# Julia is invoked as `julia` on PATH (CI: setup-julia; local: juliaup default +1.13).
#
# Exit codes:
#   0/1/2/3 — human-format linter (closing line uses human_exit; process exit follows human
#             unless json or an extra format fails closed with 2/3)
#   125     — setup failure (fetch, worktree, instantiate, output contract, cleanup)
#
# Optional env for artifact metadata only: PR_NUMBER, HEAD_SHA.
#
set -euo pipefail

SETUP_EXIT=125

root="$(
  cd "$(dirname "$0")/.." && pwd
)"
cd "$root"

BASE_REF="${1:-origin/main}"
OUTPUT_DIR_SUPPLIED=0
if [[ -n "${3:-}" ]]; then
  OUTPUT_DIR_SUPPLIED=1
  OUTPUT_DIR="$2"
  mkdir -p "${OUTPUT_DIR}"
  FORMATS_CSV="$3"
elif [[ -n "${2:-}" ]]; then
  if [[ "${2}" == */* ]] || [[ -e "${2}" ]]; then
    OUTPUT_DIR_SUPPLIED=1
    OUTPUT_DIR="$2"
    mkdir -p "${OUTPUT_DIR}"
    FORMATS_CSV="human,json"
  else
    OUTPUT_DIR="$(mktemp -d)"
    FORMATS_CSV="$2"
  fi
else
  OUTPUT_DIR="$(mktemp -d)"
  FORMATS_CSV="human,json"
fi

WORKTREE_PARENT=""
LINTER_WT=""

# shellcheck disable=SC2154
trap '
  ec=$?
  cleanup_failed=0
  if [[ -n "${LINTER_WT:-}" ]]; then
    if ! git worktree remove -f "${LINTER_WT}"; then
      echo "dogfood: cleanup: worktree remove failed for ${LINTER_WT}" >&2
      cleanup_failed=1
    fi
  fi
  if [[ -n "${WORKTREE_PARENT:-}" ]] && [[ -d "${WORKTREE_PARENT}" ]]; then
    rm -rf "${WORKTREE_PARENT}"
  fi
  if [[ "${cleanup_failed}" -eq 1 ]]; then
    ec=125
  fi
  if (( ec != 0 )); then
    exit "${ec}"
  fi
' EXIT

die_setup() {
  echo "dogfood: setup: $*" >&2
  exit "${SETUP_EXIT}"
}

if [[ "${OUTPUT_DIR_SUPPLIED}" -eq 1 ]] && [[ -e "${OUTPUT_DIR}/human.log" ]]; then
  die_setup "output directory already contains human.log (refuse overwrite): ${OUTPUT_DIR}"
fi

if [[ "${BASE_REF}" == origin/* ]]; then
  remote_ref="${BASE_REF#origin/}"
  git fetch origin "${remote_ref}" --no-tags || die_setup "fetch failed for origin/${remote_ref}"
else
  git rev-parse --verify "${BASE_REF}" >/dev/null 2>&1 || die_setup "missing base ref ${BASE_REF}"
fi

WORKTREE_PARENT="$(mktemp -d)"
LINTER_WT="${WORKTREE_PARENT}/linter-base"
git worktree add --detach "${LINTER_WT}" "${BASE_REF}" || die_setup "worktree add failed for ${BASE_REF}"

linter_sha="$(git -C "${LINTER_WT}" rev-parse HEAD)"
base_tip="$(git rev-parse "${BASE_REF}")"
[[ "${linter_sha}" == "${base_tip}" ]] || die_setup "linter worktree HEAD ${linter_sha} != base tip ${base_tip}"

JULIA_LOAD_PATH="@:@stdlib" julia --startup-file=no --project="${LINTER_WT}" \
  -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()' || die_setup "instantiate/precompile failed"

base_sha="$(git merge-base "${BASE_REF}" HEAD)"
linter_sha="$(git -C "${LINTER_WT}" rev-parse HEAD)"
pkg_version="$(sed -n -E 's/^version = "([^"]+)".*/\1/p' "${LINTER_WT}/Project.toml" | head -1)"
[[ -n "${pkg_version}" ]] || die_setup "could not read package version from linter worktree Project.toml"

julia_version_raw="$(julia --version 2>&1)" || die_setup "julia --version failed"
julia_version="$(sed -n 's/^julia version \([^ ]*\).*/\1/p' <<< "${julia_version_raw}")"
[[ -n "${julia_version}" ]] || die_setup "could not parse julia version from: ${julia_version_raw}"

run_check() {
  local fmt="$1"
  if [[ "${fmt}" == "json" ]]; then
    JULIA_LOAD_PATH="@:@stdlib" julia --startup-file=no --project="${LINTER_WT}" -m AgentRuleLint check \
      --diff "${base_sha}" \
      --config-from "${BASE_REF}" \
      --format json \
      --output "${OUTPUT_DIR}/dogfood.jsonl" 2> "${OUTPUT_DIR}/json.stderr"
    return $?
  fi
  if [[ "${fmt}" == "human" ]]; then
    JULIA_LOAD_PATH="@:@stdlib" julia --startup-file=no --project="${LINTER_WT}" -m AgentRuleLint check \
      --diff "${base_sha}" \
      --config-from "${BASE_REF}" \
      --format human > "${OUTPUT_DIR}/human.log" 2>&1
    return $?
  fi
  JULIA_LOAD_PATH="@:@stdlib" julia --startup-file=no --project="${LINTER_WT}" -m AgentRuleLint check \
    --diff "${base_sha}" \
    --config-from "${BASE_REF}" \
    --format "${fmt}" > "${OUTPUT_DIR}/${fmt}.log" 2>&1
  return $?
}

set +e
run_check human
human_exit=$?
run_check json
json_exit=$?

extra_exit=0
IFS=',' read -ra _all_fmts <<< "${FORMATS_CSV}"
for fmt in "${_all_fmts[@]}"; do
  fmt="${fmt#"${fmt%%[![:space:]]*}"}"
  fmt="${fmt%"${fmt##*[![:space:]]}"}"
  [[ -z "${fmt}" ]] && continue
  [[ "${fmt}" == "human" || "${fmt}" == "json" ]] && continue
  run_check "${fmt}"
  _xex=$?
  if [[ "${_xex}" -ne 0 ]]; then
    extra_exit="${_xex}"
  fi
done
set -e

process_exit="${human_exit}"
if [[ "${json_exit}" -ge 2 ]]; then
  process_exit="${json_exit}"
elif [[ "${extra_exit}" -ge 2 ]]; then
  process_exit="${extra_exit}"
fi

pr_number="${PR_NUMBER:-}"
head_sha="${HEAD_SHA:-}"
if [[ -z "${head_sha}" ]]; then
  head_sha="$(git rev-parse HEAD)"
fi
[[ -n "${head_sha}" ]] || die_setup "could not resolve HEAD sha"

base_ref_name="${BASE_REF#origin/}"

jq -n \
  --arg prn "${pr_number}" \
  --arg head_sha "${head_sha}" \
  --arg merge_base_sha "${base_sha}" \
  --arg base_ref "${base_ref_name}" \
  --arg linter_commit_sha "${linter_sha}" \
  --arg package_version "${pkg_version}" \
  --arg julia_version "${julia_version}" \
  --argjson human_exit_code "${human_exit}" \
  --argjson json_exit_code "${json_exit}" \
  '{
    pr_number: (if $prn == "" then null else ($prn | tonumber) end),
    head_sha: $head_sha,
    merge_base_sha: $merge_base_sha,
    base_ref: $base_ref,
    linter_commit_sha: $linter_commit_sha,
    package_version: $package_version,
    julia_version: $julia_version,
    human_exit_code: $human_exit_code,
    json_exit_code: $json_exit_code
  }' > "${OUTPUT_DIR}/meta.json"

if [[ -f "${OUTPUT_DIR}/human.log" ]]; then
  cat "${OUTPUT_DIR}/human.log"
fi

echo "dogfood: exit=${human_exit} dir=${OUTPUT_DIR}"
exit "${process_exit}"
