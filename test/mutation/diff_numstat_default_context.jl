include("mutation_lib.jl")

run_source_mutation(;
    name = "diff numstat default context",
    rel_path = "src/diff.jl",
    needle = """
        "diff",
        "-U0",
        "-z",
    """,
    replacement = """
        "diff",
        "-z",
    """,
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_numstat_context.jl"; dir = root),
)
