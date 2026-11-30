using AgentRuleLint

pol = AgentRuleLint.default_policy(normpath(joinpath(@__DIR__, "..", "..", "..")))
haskey(pol.rules, "test-integrity") || exit(42)
exit(0)
