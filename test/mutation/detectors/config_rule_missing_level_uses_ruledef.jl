using AgentRuleLint

v = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
body = "agentrulelint_version = \"$v\"\n[rules.silent-catch]\n"
raw = AgentRuleLint.load_toml_string(body, AgentRuleLint.CONFIG_FILENAME)
pol = AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
def = AgentRuleLint.RULE_DEFS_BY_ID["silent-catch"].default_level
spec = get(pol.rules, "silent-catch", nothing)
spec === nothing && exit(42)
spec.level == def || exit(42)
exit(0)
