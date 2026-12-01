include("mutation_lib.jl")

const _NEEDLE = raw"""
    viol_counts = _strip_forbid_ceiling_counts(count_violation_hits(result.violations), policy)
    exp_counts = _strip_forbid_ceiling_counts(count_expect_lines(contexts), policy)
"""

const _REPLACEMENT = raw"""
    viol_counts = count_violation_hits(result.violations)
    exp_counts = count_expect_lines(contexts)
"""

run_source_mutation(;
    name = "ratchet --write must not record forbid-level rule ceilings",
    rel_path = "src/runner.jl",
    needle = _NEEDLE,
    replacement = _REPLACEMENT,
    verify = root ->
    mutation_verify_driver(root, "test/mutation_verify_ratchet_skip_forbid.jl"; dir = root),
)
