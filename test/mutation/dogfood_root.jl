include("mutation_lib.jl")

run_source_mutation(;
    name = "dogfood honours DOGFOOD_ROOT instead of deriving root from \$0",
    rel_path = "scripts/dogfood.sh",
    needle = "  if [[ -n \"\${DOGFOOD_ROOT:-}\" ]]; then\n    local candidate=\"\${DOGFOOD_ROOT}\"\n    [[ \"\${candidate}\" == /* ]] || fail_usage \"DOGFOOD_ROOT must be an absolute path (got: \${candidate})\"\n    [[ -d \"\${candidate}\" ]] || fail_usage \"DOGFOOD_ROOT is not an existing directory (got: \${candidate})\"\n    git -C \"\${candidate}\" rev-parse --is-inside-work-tree >/dev/null 2>&1 \\\n      || fail_usage \"DOGFOOD_ROOT is not a git work tree (got: \${candidate})\"\n    cd \"\${candidate}\" && pwd\n    return\n  fi\n",
    replacement = "",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation/detectors/dogfood_root_verify.jl";
        dir = root,
    ),
)
