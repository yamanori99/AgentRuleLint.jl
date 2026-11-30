include("mutation_lib.jl")

run_source_mutation(;
    name = "expect malformed drops accepted form",
    rel_path = "src/expect.jl",
    needle = "    lines = String[\"malformed expect comment: \$problem\", EXPECT_ACCEPTED_FORM]",
    replacement = "    lines = String[\"malformed expect comment: malformed expect\"]",
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation_verify_expect_single_message.jl";
        dir = root,
    ),
)
