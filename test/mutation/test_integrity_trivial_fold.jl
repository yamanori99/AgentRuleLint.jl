include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity trivial @test folding",
    rel_path = "src/rules/test_integrity.jl",
    needle = "if fold_res == TEST_FOLD_TRIVIAL",
    replacement = "if false && fold_res == TEST_FOLD_TRIVIAL",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "const CORPUS = joinpath(\"test\", \"corpus\", \"test_integrity_trivial_true.jl\")",
                "res = AgentRuleLint.check(\".\"; paths = [CORPUS])",
                "ok = any(d -> d.rule_id == \"test-integrity\" && !d.suppressed && occursin(\"trivially true\", d.message) && d.anchor_line == 1, res.violations)",
                "exit(ok ? 0 : $(_MUTATION_VERIFY_DETECTED_EXIT))",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
