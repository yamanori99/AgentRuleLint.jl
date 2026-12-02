#!/usr/bin/env bash
# Run AgentRuleLint check --diff using the base-branch linter package (dogfood).
#
#   ./scripts/dogfood.sh [BASE_REF [OUTPUT_DIR [FORMATS]]]
#
# BASE_REF defaults to origin/main (CI: origin/${GITHUB_BASE_REF}).
# OUTPUT_DIR defaults to a fresh mktemp -d per run (never a fixed shared path).
#
# Argument grammar (unambiguous):
#   0 args: origin/main, mktemp output, human,json
#   1 arg:  BASE_REF only (same defaults)
#   2 args: BASE_REF FORMATS (arg2 is never an output directory)
#   3 args: BASE_REF OUTPUT_DIR FORMATS
#
# Human and json checks always run; extra formats in FORMATS are additive only.
#
# Julia is selected by DOGFOOD_JULIA (default: `julia`), split on whitespace into argv
# (e.g. `julia +1.13`). CI uses workflow setup-julia on PATH; local pre-push may use
# DOGFOOD_JULIA="julia +1.13" ./scripts/dogfood.sh without changing the host default.
#
# Exit codes:
#   0/1/2/3 — linter (human human-format check is authoritative when non-zero)
#   125     — setup failure (fetch, worktree, merge-base, instantiate, output
#             contract, meta.json, cleanup)
#
# Process exit vs closing line:
#   The closing line is always dogfood: exit=<human_exit> (human check only).
#   When human_exit is non-zero, the process exits with human_exit (json/extra
#   cannot mask human 1/2/3). When human_exit is 0, the process exit is
#   json_exit if non-zero, otherwise extra_exit if non-zero, otherwise 0.
#
# Optional env: PR_NUMBER, HEAD_SHA (meta); DOGFOOD_JULIA (interpreter argv only).
# DOGFOOD_LINTER_REF: when unset, use the base ref worktree linter (byte-identical to
# before head support). Set to `head` to run checks with the HEAD package and
# --config-from HEAD (informational CI only; not the merge gate).
# DOGFOOD_ROOT: when set, repository root to check (and source for git worktree add);
# must be an absolute path to an existing git work tree. Unset leaves root derived from
# `dirname "$0")/..`. Linter worktrees and OUTPUT_DIR stay outside the root (see below).
# DOGFOOD_APPROVAL_BY_REVIEW: when exactly `1`, every check adds `--approval-by-review`.
# Unset or empty leaves behaviour byte-identical to omitting it. Any other value is a
# usage error (exit 2, message names the variable) before any check runs.
#
set -euo pipefail

SETUP_EXIT=125

# Artifact basenames written under OUTPUT_DIR (refuse pre-existing when caller supplies dir).
OUTPUT_ARTIFACTS=(
  human.log
  dogfood.jsonl
  json.stderr
  meta.json
)

# Wire names from AgentRuleLint.OutputFormat (kept in sync by test/test_dogfood_script.jl).
ALLOWED_FORMATS=(human json)

die_setup() {
  echo "dogfood: setup: $*" >&2
  exit "${SETUP_EXIT}"
}

fail_usage() {
  echo "dogfood: $*" >&2
  exit 2
}

resolve_repository_root() {
  if [[ -n "${DOGFOOD_ROOT:-}" ]]; then
    local candidate="${DOGFOOD_ROOT}"
    [[ "${candidate}" == /* ]] || fail_usage "DOGFOOD_ROOT must be an absolute path (got: ${candidate})"
    [[ -d "${candidate}" ]] || fail_usage "DOGFOOD_ROOT is not an existing directory (got: ${candidate})"
    git -C "${candidate}" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
      || fail_usage "DOGFOOD_ROOT is not a git work tree (got: ${candidate})"
    cd "${candidate}" && pwd
    return
  fi
  cd "$(dirname "$0")/.." && pwd
}

validate_formats_csv() {
  local csv="$1"
  local trimmed="${csv#"${csv%%[![:space:]]*}"}"
  trimmed="${trimmed%"${trimmed##*[![:space:]]}"}"
  [[ -n "${trimmed}" ]] || die_setup "FORMATS is empty"
  local -a tokens=()
  IFS=',' read -ra tokens <<< "${trimmed}"
  local t allowed found=0
  # Space-padded string (not an array) for duplicate detection: by construction, no iteration over possibly-empty arrays; not exercised in CI.
  local seen=" "
  local allowed_list="" f sep=""
  for f in "${ALLOWED_FORMATS[@]}"; do
    allowed_list+="${sep}${f}"
    sep=", "
  done
  if ((${#tokens[@]} > 0)); then
    for t in "${tokens[@]}"; do
      t="${t#"${t%%[![:space:]]*}"}"
      t="${t%"${t##*[![:space:]]}"}"
      [[ -n "${t}" ]] || die_setup "FORMATS contains an empty entry"
      allowed=0
      for f in "${ALLOWED_FORMATS[@]}"; do
        if [[ "${t}" == "${f}" ]]; then
          allowed=1
          found=1
          break
        fi
      done
      [[ "${allowed}" -eq 1 ]] || die_setup "unknown format in FORMATS: ${t} (allowed: ${allowed_list})"
      case "${seen}" in
        *" ${t} "*) die_setup "duplicate format in FORMATS: ${t}" ;;
      esac
      seen="${seen}${t} "
    done
  fi
  [[ "${found}" -eq 1 ]] || die_setup "FORMATS must include at least one allowed format"
}

root="$(resolve_repository_root)"
cd "${root}" || die_setup "cd to repository root failed: ${root}"
if [[ -n "${DOGFOOD_ROOT:-}" ]]; then
  echo "dogfood: root=${root}" >&2
fi

# Checked tree: only git read commands and `worktree add` metadata under .git; no tracked-file writes.
# WORKTREE_PARENT: fresh mktemp -d for the base-ref linter worktree (removed on EXIT).
# OUTPUT_DIR: caller path or mktemp -d for human.log, meta.json, and other artifacts.

WORKTREE_PARENT=""
LINTER_WT=""
LINTER_PROJECT=""
LINTER_WT_IS_GIT_WORKTREE=0
CONFIG_FROM_REF=""
OUTPUT_DIR=""

# shellcheck disable=SC2154
trap '
  ec=$?
  cleanup_failed=0
  if [[ "${LINTER_WT_IS_GIT_WORKTREE:-0}" -eq 1 ]] && [[ -n "${LINTER_WT:-}" ]]; then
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

if [[ $# -gt 3 ]]; then
  die_setup "too many arguments (expected at most 3: BASE_REF [OUTPUT_DIR [FORMATS]])"
fi

BASE_REF="${1:-origin/main}"
OUTPUT_DIR_SUPPLIED=0
FORMATS_CSV="human,json"

case $# in
  0 | 1)
    ;;
  2)
    FORMATS_CSV="$2"
    ;;
  3)
    OUTPUT_DIR_SUPPLIED=1
    OUTPUT_DIR="$2"
    FORMATS_CSV="$3"
    ;;
esac

validate_formats_csv "${FORMATS_CSV}"

DOGFOOD_JULIA_CMD=(julia)
if [[ -n "${DOGFOOD_JULIA:-}" ]]; then
  if [[ "${DOGFOOD_JULIA}" == *$'\n'* || "${DOGFOOD_JULIA}" == *$'\r'* ]]; then
    die_setup "DOGFOOD_JULIA must not contain a newline"
  fi
  read -r -a DOGFOOD_JULIA_CMD <<< "${DOGFOOD_JULIA}"
fi
[[ ${#DOGFOOD_JULIA_CMD[@]} -gt 0 ]] || die_setup "DOGFOOD_JULIA is empty"
if ! command -v "${DOGFOOD_JULIA_CMD[0]}" >/dev/null 2>&1; then
  die_setup "julia command not found: ${DOGFOOD_JULIA_CMD[*]}"
fi
if ! julia_version_raw="$("${DOGFOOD_JULIA_CMD[@]}" --version 2>&1)"; then
  die_setup "julia --version failed for: ${DOGFOOD_JULIA_CMD[*]}"
fi
julia_version="$(sed -n 's/^julia version \([^ ]*\).*/\1/p' <<< "${julia_version_raw}")"
[[ -n "${julia_version}" ]] || die_setup "could not parse julia version from: ${julia_version_raw}"
julia_command="${DOGFOOD_JULIA_CMD[*]}"

if [[ -z "${OUTPUT_DIR}" ]]; then
  OUTPUT_DIR="$(mktemp -d)"
fi

if [[ "${OUTPUT_DIR_SUPPLIED}" -eq 1 ]]; then
  mkdir -p "${OUTPUT_DIR}"
fi

refuse_existing_output_artifacts() {
  local name
  for name in "${OUTPUT_ARTIFACTS[@]}"; do
    if [[ -e "${OUTPUT_DIR}/${name}" ]]; then
      die_setup "output directory already contains ${name} (refuse overwrite): ${OUTPUT_DIR}"
    fi
  done
  IFS=',' read -ra _guard_fmts <<< "${FORMATS_CSV}"
  local fmt
  if ((${#_guard_fmts[@]} > 0)); then
    for fmt in "${_guard_fmts[@]}"; do
      fmt="${fmt#"${fmt%%[![:space:]]*}"}"
      fmt="${fmt%"${fmt##*[![:space:]]}"}"
      [[ -z "${fmt}" ]] && continue
      [[ "${fmt}" == "human" || "${fmt}" == "json" ]] && continue
      if [[ -e "${OUTPUT_DIR}/${fmt}.log" ]]; then
        die_setup "output directory already contains ${fmt}.log (refuse overwrite): ${OUTPUT_DIR}"
      fi
    done
  fi
}

if [[ "${OUTPUT_DIR_SUPPLIED}" -eq 1 ]]; then
  refuse_existing_output_artifacts
fi

LINTER_REF_MODE="base"
if [[ -n "${DOGFOOD_LINTER_REF:-}" ]]; then
  if [[ "${DOGFOOD_LINTER_REF}" == "head" ]]; then
    LINTER_REF_MODE="head"
  elif [[ "${DOGFOOD_LINTER_REF}" == "base" ]]; then
    LINTER_REF_MODE="base"
  else
    fail_usage "DOGFOOD_LINTER_REF must be unset, base, or head (got: ${DOGFOOD_LINTER_REF})"
  fi
fi

if [[ "${BASE_REF}" == origin/* ]]; then
  remote_ref="${BASE_REF#origin/}"
  git fetch origin "${remote_ref}" --no-tags || die_setup "fetch failed for origin/${remote_ref}"
else
  git rev-parse --verify "${BASE_REF}" >/dev/null 2>&1 || die_setup "missing base ref ${BASE_REF}"
fi

CONFIG_FROM_REF="${BASE_REF}"

if [[ "${LINTER_REF_MODE}" == "head" ]]; then
  LINTER_PROJECT="${root}"
  linter_sha="$(git rev-parse HEAD)"
  JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_PROJECT}" \
    -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()' || die_setup "instantiate/precompile failed"
  CONFIG_FROM_REF="HEAD"
else
  # BEGIN DOGFOOD_BASE_LINTER_SETUP (golden-locked in test/test_dogfood_base_linter_setup.jl)
  # shellcheck shell=bash
  WORKTREE_PARENT="$(mktemp -d)"
  LINTER_WT="${WORKTREE_PARENT}/linter-base"
  git worktree add --detach "${LINTER_WT}" "${BASE_REF}" || die_setup "worktree add failed for ${BASE_REF}"
  export LINTER_WT_IS_GIT_WORKTREE=1

  linter_sha="$(git -C "${LINTER_WT}" rev-parse HEAD)"
  base_tip="$(git rev-parse "${BASE_REF}")"
  [[ "${linter_sha}" == "${base_tip}" ]] || die_setup "linter worktree HEAD ${linter_sha} != base tip ${base_tip}"

  JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_WT}" \
    -e 'using Pkg; Pkg.instantiate(); Pkg.precompile()' || die_setup "instantiate/precompile failed"
  # END DOGFOOD_BASE_LINTER_SETUP

  LINTER_PROJECT="${LINTER_WT}"
fi

if ! base_sha="$(git merge-base "${BASE_REF}" HEAD 2>/dev/null)" || [[ -z "${base_sha}" ]]; then
  die_setup "no merge-base between ${BASE_REF} and HEAD"
fi
linter_sha="$(git -C "${LINTER_PROJECT}" rev-parse HEAD)"
pkg_version="$(sed -n -E 's/^version = "([^"]+)".*/\1/p' "${LINTER_PROJECT}/Project.toml" | head -1)"
[[ -n "${pkg_version}" ]] || die_setup "could not read package version from linter project Project.toml"

APPROVAL_BY_REVIEW=0
if [[ -n "${DOGFOOD_APPROVAL_BY_REVIEW:-}" ]]; then
  if [[ "${DOGFOOD_APPROVAL_BY_REVIEW}" == "1" ]]; then
    APPROVAL_BY_REVIEW=1
  else
    echo "dogfood: DOGFOOD_APPROVAL_BY_REVIEW must be unset, empty, or exactly 1 (got: ${DOGFOOD_APPROVAL_BY_REVIEW})" >&2
    exit 2
  fi
fi

CHECK_APPROVAL_ARGS=()
if [[ "${APPROVAL_BY_REVIEW}" -eq 1 ]]; then
  CHECK_APPROVAL_ARGS=(--approval-by-review)
fi

DOGFOOD_EXCLUDE_ARGS=()
resolve_dogfood_exclude_args() {
  local help_text
  if ! help_text="$(JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_PROJECT}" -m AgentRuleLint --help 2>&1)"; then
    die_setup "AgentRuleLint --help failed for linter project ${LINTER_PROJECT}"
  fi
  if grep -q -- '--dogfood-excludes' <<< "${help_text}"; then
    DOGFOOD_EXCLUDE_ARGS=(--dogfood-excludes)
  fi
  return 0
}
resolve_dogfood_exclude_args

run_check() {
  local fmt="$1"
  if [[ "${fmt}" == "json" ]]; then
    JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_PROJECT}" -m AgentRuleLint check \
      --diff "${base_sha}" \
      --config-from "${CONFIG_FROM_REF}" \
      ${DOGFOOD_EXCLUDE_ARGS[@]+"${DOGFOOD_EXCLUDE_ARGS[@]}"} \
      ${CHECK_APPROVAL_ARGS[@]+"${CHECK_APPROVAL_ARGS[@]}"} \
      --format json \
      --output "${OUTPUT_DIR}/dogfood.jsonl" 2> "${OUTPUT_DIR}/json.stderr"
    return $?
  fi
  if [[ "${fmt}" == "human" ]]; then
    JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_PROJECT}" -m AgentRuleLint check \
      --diff "${base_sha}" \
      --config-from "${CONFIG_FROM_REF}" \
      ${DOGFOOD_EXCLUDE_ARGS[@]+"${DOGFOOD_EXCLUDE_ARGS[@]}"} \
      ${CHECK_APPROVAL_ARGS[@]+"${CHECK_APPROVAL_ARGS[@]}"} \
      --format human > "${OUTPUT_DIR}/human.log" 2>&1
    return $?
  fi
  JULIA_LOAD_PATH="@:@stdlib" "${DOGFOOD_JULIA_CMD[@]}" --startup-file=no --project="${LINTER_PROJECT}" -m AgentRuleLint check \
    --diff "${base_sha}" \
    --config-from "${CONFIG_FROM_REF}" \
    ${DOGFOOD_EXCLUDE_ARGS[@]+"${DOGFOOD_EXCLUDE_ARGS[@]}"} \
    ${CHECK_APPROVAL_ARGS[@]+"${CHECK_APPROVAL_ARGS[@]}"} \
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
if ((${#_all_fmts[@]} > 0)); then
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
fi
set -e

if [[ "${human_exit}" -ne 0 ]]; then
  process_exit="${human_exit}"
else
  process_exit=0
  if [[ "${json_exit}" -ne 0 ]]; then
    process_exit="${json_exit}"
  elif [[ "${extra_exit}" -ne 0 ]]; then
    process_exit="${extra_exit}"
  fi
fi

pr_number="${PR_NUMBER:-}"
head_sha="${HEAD_SHA:-}"
if [[ -z "${head_sha}" ]]; then
  head_sha="$(git rev-parse HEAD)"
fi
[[ -n "${head_sha}" ]] || die_setup "could not resolve HEAD sha"

base_ref_name="${BASE_REF#origin/}"

meta_root=""
if [[ -n "${DOGFOOD_ROOT:-}" ]]; then
  meta_root="${root}"
fi

if ! jq -n \
  --arg prn "${pr_number}" \
  --arg head_sha "${head_sha}" \
  --arg merge_base_sha "${base_sha}" \
  --arg base_ref "${base_ref_name}" \
  --arg linter_commit_sha "${linter_sha}" \
  --arg package_version "${pkg_version}" \
  --arg julia_version "${julia_version}" \
  --arg julia_command "${julia_command}" \
  --arg julia_version_raw "${julia_version_raw}" \
  --arg root "${meta_root}" \
  --argjson human_exit_code "${human_exit}" \
  --argjson json_exit_code "${json_exit}" \
  --argjson approval_by_review "${APPROVAL_BY_REVIEW}" \
  --arg linter_ref "${LINTER_REF_MODE}" \
  '{
    pr_number: (if $prn == "" then null else ($prn | tonumber) end),
    head_sha: $head_sha,
    merge_base_sha: $merge_base_sha,
    base_ref: $base_ref,
    linter_ref: $linter_ref,
    linter_commit_sha: $linter_commit_sha,
    package_version: $package_version,
    julia_version: $julia_version,
    julia_command: $julia_command,
    julia_version_raw: $julia_version_raw,
    human_exit_code: $human_exit_code,
    json_exit_code: $json_exit_code,
    approval_by_review: ($approval_by_review != 0)
  }
  | if $root == "" then . else . + {root: $root} end' > "${OUTPUT_DIR}/meta.json"; then
  die_setup "failed to write meta.json"
fi

if [[ -f "${OUTPUT_DIR}/human.log" ]]; then
  cat "${OUTPUT_DIR}/human.log"
fi

echo "dogfood: exit=${human_exit} dir=${OUTPUT_DIR}"
exit "${process_exit}"
