include("mutation_lib.jl")

run_source_mutation(;
    name = "expect extraction falls back to text scan on parsed Julia",
    rel_path = "src/runner.jl",
    needle = "            extract_expect_lines(parsed.normalized, tree)",
    replacement = "            extract_expect_lines_from_line_tokenize(parsed.normalized)",
    verify = root -> mutation_verify_driver(root, "test/mutation_verify_expect_marker_string.jl"; dir = root),
)
