include("mutation_lib.jl")

const _UNKNOWN_RULE_VERIFY = """
using AgentRuleLint
ver = string(AgentRuleLint.AGENTRULELINT_VERSION.major, ".", AgentRuleLint.AGENTRULELINT_VERSION.minor)
body = "agentrulelint_version = \\"" * ver * "\\"\\n" *
    "[rules.silent-cath]\\nlevel = \\"deny\\"\\n"
raw = AgentRuleLint.load_toml_string(body, "fixture")
try
    AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
    exit(42)
catch err
    err isa AgentRuleLint.ConfigError || rethrow(err)
    exit(0)
end
"""

run_source_mutation(;
    name = "config rejects unknown rules.<id>",
    rel_path = "src/config.jl",
    needle = raw"""_validate_config_rule_id!(id, "rules.$id")""",
    replacement = "",
    replace_count = 2,
    verify = root -> mutation_verify_script(root, _UNKNOWN_RULE_VERIFY; dir = root),
)
