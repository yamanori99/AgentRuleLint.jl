include("mutation_lib.jl")

const _REMOVED_DEFAULT_FORMAT_VERIFY = """
using AgentRuleLint
ver = string(AgentRuleLint.AGENTRULELINT_VERSION.major, ".", AgentRuleLint.AGENTRULELINT_VERSION.minor)
body = "agentrulelint_version = \\"" * ver * "\\"\\ndefault_format = \\"human\\"\\n"
raw = AgentRuleLint.load_toml_string(body, "fixture")
try
    AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
    exit(42)
catch err
    err isa AgentRuleLint.ConfigError || rethrow(err)
    occursin("default_format was removed", err.msg) || exit(43)
    exit(0)
end
"""

run_source_mutation(;
    name = "config rejects removed presentation keys",
    rel_path = "src/config.jl",
    needle = "_reject_removed_presentation_keys!(raw)",
    replacement = "",
    verify = root -> mutation_verify_script(root, _REMOVED_DEFAULT_FORMAT_VERIFY; dir = root),
)
