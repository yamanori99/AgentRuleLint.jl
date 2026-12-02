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
