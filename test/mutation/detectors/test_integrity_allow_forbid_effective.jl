using AgentRuleLint
using TOML

dir = mktempdir()
try
    mkpath(joinpath(dir, "test"))
    write(
        joinpath(dir, ".AgentRuleLint.jl.toml"),
        """
        agentrulelint_version = \"0.1\"

        [rules.test-integrity]
        level = \"allow\"
        """,
    )
    write(joinpath(dir, "test", "case.jl"), "@test true\n")
    pol = AgentRuleLint.load_policy(dir)
    eff = AgentRuleLint.test_integrity_effective_level(
        pol,
        AgentRuleLint.TestIntegrityDetection.TRIVIAL_TEST,
    )
    eff == AgentRuleLint.Level.FORBID || exit(42)
    res = AgentRuleLint.check(dir; paths = [joinpath("test", "case.jl")], config_path = joinpath(dir, ".AgentRuleLint.jl.toml"))
    ok = any(
        d -> d.rule_id == "test-integrity" && d.level == AgentRuleLint.Level.FORBID,
        res.violations,
    )
    ok || exit(42)
    exit(0)
finally
    rm(dir, recursive = true, force = true)
end
