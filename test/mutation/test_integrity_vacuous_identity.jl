include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity vacuous same-expression ===",
    rel_path = "src/syntax/test_condition_vacuous.jl",
    needle = raw"""    _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    replacement = raw"""    false && _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/test_integrity_mutation_vacuous_identity.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
