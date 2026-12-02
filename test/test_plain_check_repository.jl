@testset "plain check on repository (default file set)" begin
    res = AgentRuleLint.check(ROOT)
    must_fix = AgentRuleLint.must_fix_active_violations(res.violations)
    corpus_prefix = "test/corpus/"
    outside = filter(must_fix) do v
        path = AgentRuleLint.normalize_path(v.path)
        return !startswith(path, corpus_prefix)
    end
    if !isempty(outside)
        lines = String[
            "$(v.rule_id) $(AgentRuleLint.normalize_path(v.path)):$(v.span.start_line):$(v.span.start_col) $(v.message)" for
                v in sort(outside; by = v -> (v.path, v.span.start_line, v.rule_id))
        ]
        error("plain check reported must-fix findings outside test/corpus:\n" * join(lines, "\n"))
    end
    @test isempty(outside)
    @test res.exit_code == 0
end
