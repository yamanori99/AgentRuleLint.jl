include("mutation_lib.jl")

run_source_mutation(;
    name = "dogfood passes --approval-by-review to every check when env is 1",
    rel_path = "scripts/dogfood.sh",
    needle = "      \${CHECK_APPROVAL_ARGS[@]+\"\${CHECK_APPROVAL_ARGS[@]}\"} \\\n      --format human > \"\${OUTPUT_DIR}/human.log\" 2>&1",
    replacement = "      --format human > \"\${OUTPUT_DIR}/human.log\" 2>&1",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation/detectors/dogfood_approval_by_review_verify.jl";
        dir = root,
    ),
)
