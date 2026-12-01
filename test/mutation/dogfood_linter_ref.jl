include("mutation_lib.jl")

run_source_mutation(;
    name = "dogfood head linter passes --config-from HEAD",
    rel_path = "scripts/dogfood.sh",
    needle = "  CONFIG_FROM_REF=\"HEAD\"",
    replacement = "  CONFIG_FROM_REF=\"\${BASE_REF}\"",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation/detectors/dogfood_linter_ref_verify.jl";
        dir = root,
    ),
)
