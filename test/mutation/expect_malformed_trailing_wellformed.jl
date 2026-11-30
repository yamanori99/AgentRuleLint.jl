include("mutation_lib.jl")

run_source_mutation(;
    name = "expect malformed trailing well-formed",
    rel_path = "src/expect.jl",
    needle = """
        m_ok = match(r"^(\\S+)\\s+reason=\\"([^\\"]+)\\"\$", rest)
    """,
    replacement = """
        m_ok = match(r"^(\\S+)\\s+reason=\\"([^\\"]+)\\"", rest)
    """,
    verify = root -> mutation_verify_driver(
        root,
        "test/test_expect_mutation_trailing_wellformed.jl";
        dir = root,
    ),
)
