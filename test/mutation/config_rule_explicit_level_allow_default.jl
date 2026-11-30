include("mutation_lib.jl")

const _EXPLICIT_ALLOW_DEFAULT_VERIFY = """
using AgentRuleLint
ver = string(AgentRuleLint.AGENTRULELINT_VERSION.major, ".", AgentRuleLint.AGENTRULELINT_VERSION.minor)
body = "agentrulelint_version = \\"" * ver * "\\"\\n" *
    "[rules.\\"test-integrity-skip-reason\\"]\\n"
raw = AgentRuleLint.load_toml_string(body, "fixture")
try
    AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
    exit(42)
catch err
    err isa AgentRuleLint.ConfigError || rethrow(err)
    occursin("must be set explicitly", sprint(showerror, err)) || exit(42)
    exit(0)
end
"""

run_source_mutation(;
    name = "config allow-default rule table may omit level",
    rel_path = "src/config.jl",
    needle = "    _config_rule_level_must_be_explicit!(id, \"rules.\$id\")",
    replacement = "",
    verify = root -> mutation_verify_script(root, _EXPLICIT_ALLOW_DEFAULT_VERIFY; dir = root),
)
