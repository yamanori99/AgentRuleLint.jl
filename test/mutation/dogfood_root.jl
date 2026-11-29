include("mutation_lib.jl")

run_source_mutation(;
    name = "dogfood honours DOGFOOD_ROOT instead of deriving root from \$0",
    rel_path = "scripts/dogfood.sh",
    needle = raw"""  if [[ -n "${DOGFOOD_ROOT:-}" ]]; then
    local candidate="${DOGFOOD_ROOT}"
    [[ "${candidate}" == /* ]] || fail_usage "DOGFOOD_ROOT must be an absolute path (got: ${candidate})"
    [[ -d "${candidate}" ]] || fail_usage "DOGFOOD_ROOT is not an existing directory (got: ${candidate})"
    git -C "${candidate}" rev-parse --is-inside-work-tree >/dev/null 2>&1 \
      || fail_usage "DOGFOOD_ROOT is not a git work tree (got: ${candidate})"
    cd "${candidate}" && pwd
    return
  fi
""",
    replacement = "",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation/detectors/dogfood_root_verify.jl";
        dir = root,
    ),
)