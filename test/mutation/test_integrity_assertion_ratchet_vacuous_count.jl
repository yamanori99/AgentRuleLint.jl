include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity assertion ratchet counts vacuous @test",
    rel_path = "src/rules/test_integrity.jl",
    needle = "    vac == TEST_COND_EXACT_TRIVIAL && return (0, false)",
    replacement = "    false && vac == TEST_COND_EXACT_TRIVIAL && return (0, false)",
    verify = root -> begin
        cmd = _julia_project_cmd(root, "test/mutation_verify_assertion_ratchet_vacuous.jl")
        return mutation_verify_detected(cmd; dir = root)
    end,
)
