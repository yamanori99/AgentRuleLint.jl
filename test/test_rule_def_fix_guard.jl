@testset "RuleDef fix text is single-sourced" begin
    rules_dir = joinpath(ROOT, "src", "rules")
    texts = String[]
    for def in AgentRuleLint.RULE_DEFS
        isempty(def.fix) && continue
        push!(texts, def.fix)
        src = joinpath(rules_dir, def.source_file)
        body = read(src, String)
        @test occursin(def.fix, body)
    end
    for (name, path) in (
            ("registry.jl", joinpath(rules_dir, "registry.jl")),
            ("common.jl", joinpath(rules_dir, "common.jl")),
        )
        for fix in texts
            body = read(path, String)
            occursin(fix, body) &&
                error("fix text $(repr(fix)) must not appear in $name (RuleDef only)")
        end
    end
    other_rules = Set(readdir(rules_dir))
    for def in AgentRuleLint.RULE_DEFS
        pop!(other_rules, def.source_file, nothing)
    end
    for infra in ("builtin_rules.jl", "common.jl", "project_rules.jl", "registry.jl")
        pop!(other_rules, infra, nothing)
    end
    for name in other_rules
        endswith(name, ".jl") || continue
        body = read(joinpath(rules_dir, name), String)
        occursin("RuleDef(", body) && continue
        for fix in texts
            occursin(fix, body) || continue
            error("fix text $(repr(fix)) appears outside RuleDef in $name")
        end
    end
end
