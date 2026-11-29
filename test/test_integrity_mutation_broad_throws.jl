using AgentRuleLint
using TOML

raw = TOML.parsefile(
    joinpath(@__DIR__, "goldens", "output", "minimal_config", ".AgentRuleLint.jl.toml"),
)
withenv("AGENTRULELINT_TI_HEURISTIC_MUTATION" => "1") do
    dir = mktempdir()
    try
        cfg = joinpath(dir, ".AgentRuleLint.jl.toml")
        open(cfg, "w") do io
            TOML.print(io, raw)
        end
        res = AgentRuleLint.check(
            ".";
            paths = [joinpath("test", "corpus", "test_integrity_broad_throws.jl")],
            config_path = cfg,
        )
        ok = any(d -> d.rule_id == "test-integrity" && !d.suppressed, res.violations)
        exit(ok ? 0 : 2)
    finally
        rm(dir, recursive = true, force = true)
    end
end
