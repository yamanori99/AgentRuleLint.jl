using Test

const ROOT = normpath(@__DIR__, "..", "..", "..")

try
    pin = "$(AgentRuleLint.AGENTRULELINT_VERSION.major).$(AgentRuleLint.AGENTRULELINT_VERSION.minor)"
    body = """
    agentrulelint_version = \"$pin\"
    [rules.silent-catch]
    level = \"deny\"
    intent = \"override\"
    """
    raw = AgentRuleLint.load_toml_string(body, "fixture")
    AgentRuleLint.policy_from_dict(raw, joinpath(ROOT, ".AgentRuleLint.jl.toml"))
    exit(2)
catch err
    if err isa AgentRuleLint.ConfigError &&
            occursin("rules.silent-catch.intent must not appear in config", err.msg) &&
            occursin("agentrulelint explain silent-catch", err.msg)
        exit(0)
    end
    rethrow(err)
end
