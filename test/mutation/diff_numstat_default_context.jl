include("mutation_lib.jl")

run_source_mutation(;
    name = "diff unified default context instead of -U0",
    rel_path = "src/diff.jl",
    needle = """
        "diff",
        "-U0",
        "-M",
    """,
    replacement = """
        "diff",
        "-M",
    """,
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_numstat_context.jl"; dir = root),
)