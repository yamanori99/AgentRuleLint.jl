include("mutation_lib.jl")

run_source_mutation(;
    name = "dogfood CHECK_APPROVAL_ARGS needs bash 3.2 empty-array guard",
    rel_path = "scripts/dogfood.sh",
    needle = "\${CHECK_APPROVAL_ARGS[@]+\"\${CHECK_APPROVAL_ARGS[@]}\"}",
    replacement = "\"\${CHECK_APPROVAL_ARGS[@]}\"",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation/detectors/dogfood_bash_array_guard_verify.jl";
        dir = root,
    ),
)
