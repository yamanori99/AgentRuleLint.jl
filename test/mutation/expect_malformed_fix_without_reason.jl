include("mutation_lib.jl")

run_source_mutation(;
    name = "expect malformed fix without reason",
    rel_path = "src/expect.jl",
    needle = """    elseif rule_ref !== nothing && reason !== nothing
            r = String(rule_ref)
            reason_s = String(reason)
            if !isempty(strip(reason_s))
                push!(lines, "  fix: # agentrulelint-expect: \$r reason=\\"\$reason_s\\"")
            end
    """,
    replacement = """    elseif rule_ref !== nothing
            r = String(rule_ref)
            push!(lines, "  fix: # agentrulelint-expect: \$r reason=\\"...\\"")
    """,
    verify = root -> mutation_verify_driver(
        root,
        "test/mutation_verify_expect_fix_without_reason.jl";
        dir = root,
    ),
)
