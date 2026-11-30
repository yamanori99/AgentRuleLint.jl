using AgentRuleLint

pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
body = """
agentrulelint_version = \"$pin\"
[rules.silent-catch]
level = \"deny\"
intent = \"override\"
"""
try
    raw = AgentRuleLint.load_toml_string(body, "fixture")
    pol = AgentRuleLint.policy_from_dict(raw, joinpath(@__DIR__, "..", "..", "..", ".AgentRuleLint.jl.toml"))
    spec = get(pol.rules, "silent-catch", nothing)
    spec === nothing && exit(1)
    spec.intent == "override" || exit(1)
    exit(42)
catch err
    if err isa AgentRuleLint.ConfigError
        if occursin("must not appear in config", err.msg) &&
                occursin("agentrulelint explain silent-catch", err.msg)
            exit(0)
        end
        if occursin("unknown key 'intent'", err.msg)
            exit(0)
        end
    end
    rethrow(err)
end
