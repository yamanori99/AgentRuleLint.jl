include("mutation_lib.jl")

run_source_mutation(;
    name = "diff hunk header vs content cross-check removal",
    rel_path = "src/diff.jl",
    needle = "if stats.new_sum != add || stats.old_sum != del",
    replacement = "if false",
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_numstat_context.jl"; dir = root),
)
