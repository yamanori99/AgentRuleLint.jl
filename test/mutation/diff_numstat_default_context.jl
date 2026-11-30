include("mutation_lib.jl")

run_source_mutation(;
    name = "diff unified default context instead of -U0",
    rel_path = "src/diff.jl",
    needle = """
            "-U0",
            "-M",
            "--no-color",
            "--no-ext-diff",
            "--no-textconv",
            "--text",
    """,
    replacement = """
            "-M",
            "--no-color",
            "--no-ext-diff",
            "--no-textconv",
            "--text",
    """,
    verify = root ->
    mutation_verify_driver(root, "test/mutation_verify_numstat_default_context.jl"; dir = root),
)
