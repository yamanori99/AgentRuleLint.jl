using AgentRuleLint

v = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
body = "agentrulelint_version = \"$v\"\n[rules.\"test-integrity-skip-reason\"]\n"
err = nothing
try
    raw = AgentRuleLint.load_toml_string(body, AgentRuleLint.CONFIG_FILENAME)
    AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
    exit(42)
catch e
    e isa AgentRuleLint.ConfigError || rethrow()
    err = e
end
err isa AgentRuleLint.ConfigError || exit(42)
occursin("must be set explicitly", sprint(showerror, err)) || exit(42)
exit(0)
