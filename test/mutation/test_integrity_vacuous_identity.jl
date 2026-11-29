include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity vacuous same-expression ===",
    rel_path = "src/syntax/test_condition_vacuous.jl",
    needle = raw"""    _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    replacement = raw"""    false && _expr_same_identity_compare_trivial(node, src, pos) && return TEST_COND_EXACT_TRIVIAL""",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "const CORPUS = joinpath(\"test\", \"corpus\", \"test_integrity_vacuous_exact.jl\")",
                "src = read(CORPUS, String)",
                "id_lines = Int[]",
                "for (i, line) in enumerate(split(src, '\\n'))",
                "    occursin(\"@test\", line) && occursin(\"x === x\", line) && push!(id_lines, i)",
                "    occursin(\"@test\", line) && occursin(\"!(x !== x)\", line) && push!(id_lines, i)",
                "end",
                "res = AgentRuleLint.check(\".\"; paths = [CORPUS])",
                "ok = any(d -> d.rule_id == \"test-integrity\" && !d.suppressed && occursin(\"trivially true\", d.message) && d.anchor_line in id_lines, res.violations)",
                "exit(ok ? 0 : $(_MUTATION_VERIFY_DETECTED_EXIT))",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
