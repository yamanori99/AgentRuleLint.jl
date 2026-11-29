#!/usr/bin/env bash
# CI helper: run scripts/dogfood.sh bytes from the pull-request base ref, not the PR tree.
#
# dogfood.sh resolves the repository root from $0 (../ from scripts/). In GitHub Actions the
# verdict script path must stay outside GITHUB_WORKSPACE, so we materialize base-script bytes
# under RUNNER_TEMP and run them from a detached worktree copy whose tree matches HEAD.
#
# No other repository files are sourced; dogfood.sh uses git only (fetch, worktree, merge-base).
#
# Usage:
#   run   — prepare and exec dogfood (CI step)
#   prove — prepare only; log paths and script_sha256 (hermetic tests)
#
set -euo pipefail

die() {
  echo "ci_dogfood_from_base: $*" >&2
  exit 1
}

need_var() {
  local name="$1"
  [[ -n "${!name:-}" ]] || die "${name} is unset"
}

path_is_under() {
  local child="$1" parent="$2"
  child="$(cd "$(dirname "${child}")" && pwd)/$(basename "${child}")"
  parent="$(cd "${parent}" && pwd)"
  case "${child}" in
    "${parent}" | "${parent}/"*) return 0 ;;
  esac
  return 1
}

resolve_runner_temp() {
  if [[ -n "${RUNNER_TEMP:-}" ]]; then
    printf '%s' "${RUNNER_TEMP}"
    return 0
  fi
  if [[ -n "${CI_DOGFOOD_RUNNER_TEMP:-}" ]]; then
    printf '%s' "${CI_DOGFOOD_RUNNER_TEMP}"
    return 0
  fi
  mktemp -d
}

# Sets: CI_DOGFOOD_RUN_SCRIPT, CI_DOGFOOD_GIT_BASE_REF, CI_DOGFOOD_BASE_SHA, CI_DOGFOOD_SCRIPT_SHA256
ci_dogfood_prepare() {
  need_var GITHUB_WORKSPACE
  need_var GITHUB_BASE_REF

  local ws rt base_ref git_base_ref extracted wt_parent run_wt run_script base_sha digest
  ws="$(cd "${GITHUB_WORKSPACE}" && pwd)"
  rt="$(resolve_runner_temp)"
  base_ref="${GITHUB_BASE_REF}"
  git_base_ref="origin/${base_ref}"

  if path_is_under "${rt}" "${ws}"; then
    die "RUNNER_TEMP must not be inside GITHUB_WORKSPACE"
  fi

  git -C "${ws}" rev-parse --verify "${git_base_ref}^{commit}" >/dev/null 2>&1 \
    || die "missing base ref ${git_base_ref}"

  git -C "${ws}" cat-file -e "${git_base_ref}:scripts/dogfood.sh" 2>/dev/null \
    || die "base ref has no scripts/dogfood.sh (${git_base_ref})"

  base_sha="$(git -C "${ws}" rev-parse "${git_base_ref}^{commit}")"

  extracted="${rt}/dogfood-base.sh"
  git -C "${ws}" show "${git_base_ref}:scripts/dogfood.sh" > "${extracted}"
  chmod 0755 "${extracted}"

  if path_is_under "${extracted}" "${ws}"; then
    die "refuse: extracted script path is inside GITHUB_WORKSPACE: ${extracted}"
  fi

  wt_parent="${rt}/dogfood-wt-parent"
  run_wt="${wt_parent}/run"
  rm -rf "${wt_parent}"
  mkdir -p "${wt_parent}"
  git -C "${ws}" worktree add --detach "${run_wt}" HEAD >&2

  mkdir -p "${run_wt}/scripts"
  install -m 0755 "${extracted}" "${run_wt}/scripts/dogfood.sh"
  run_script="${run_wt}/scripts/dogfood.sh"

  if path_is_under "${run_script}" "${ws}"; then
    die "refuse: dogfood runner script is inside GITHUB_WORKSPACE: ${run_script}"
  fi

  if ! cmp -s "${extracted}" "${run_script}"; then
    die "runner script bytes differ from base extraction"
  fi

  if command -v sha256sum >/dev/null 2>&1; then
    digest="$(sha256sum "${extracted}" | awk '{print $1}')"
  else
    digest="$(shasum -a 256 "${extracted}" | awk '{print $1}')"
  fi

  echo "ci_dogfood_from_base: base_sha=${base_sha}" >&2
  echo "ci_dogfood_from_base: script_sha256=${digest}" >&2
  echo "ci_dogfood_from_base: extracted_path=${extracted}" >&2
  echo "ci_dogfood_from_base: runner_script=${run_script}" >&2

  CI_DOGFOOD_RUN_SCRIPT="${run_script}"
  CI_DOGFOOD_GIT_BASE_REF="${git_base_ref}"
  CI_DOGFOOD_BASE_SHA="${base_sha}"
  CI_DOGFOOD_SCRIPT_SHA256="${digest}"
}

case "${1:-}" in
  prove)
    ci_dogfood_prepare
    printf '%s\n' "${CI_DOGFOOD_RUN_SCRIPT}"
    printf '%s\n' "${CI_DOGFOOD_SCRIPT_SHA256}"
    ;;
  run)
    need_var DOGFOOD_DIR
    ci_dogfood_prepare
    "${CI_DOGFOOD_RUN_SCRIPT}" "${CI_DOGFOOD_GIT_BASE_REF}" "${DOGFOOD_DIR}" "human,json"
    ;;
  *)
    die "usage: $0 run|prove"
    ;;
esac