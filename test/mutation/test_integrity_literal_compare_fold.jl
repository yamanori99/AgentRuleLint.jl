include("mutation_lib.jl")

run_source_mutation(;
    name = "test-integrity literal comparison fold",
    rel_path = "src/syntax/test_value_fold.jl",
    needle = raw"""        l isa Int && r isa Int && return l < r""",
    replacement = raw"""        l isa Int && r isa Int && return nothing""",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "const CORPUS = joinpath(\"test\", \"corpus\", \"test_integrity_vacuous_exact.jl\")",
                "src = read(CORPUS, String)",
                "line = findfirst(l -> occursin(\"@test 1 < 2\", l), split(src, '\\n'))",
                "line === nothing && exit(1)",
                "res = AgentRuleLint.check(\".\"; paths = [CORPUS])",
                "ok = any(d -> d.rule_id == \"test-integrity\" && !d.suppressed && occursin(\"trivially true\", d.message) && d.anchor_line == line, res.violations)",
                "exit(ok ? 0 : $(_MUTATION_VERIFY_DETECTED_EXIT))",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
