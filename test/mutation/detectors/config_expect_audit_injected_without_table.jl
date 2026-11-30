using AgentRuleLint

v = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
body = "agentrulelint_version = \"$v\"\n[rules.protected-paths]\nlevel = \"forbid\"\n"
raw = AgentRuleLint.load_toml_string(body, AgentRuleLint.CONFIG_FILENAME)
pol = AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
haskey(pol.rules, "expect-audit") || exit(42)
pol.rules["expect-audit"].level == AgentRuleLint.Level.FORBID || exit(42)
exit(0)
