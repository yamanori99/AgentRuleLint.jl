include("mutation_lib.jl")

const _EXPECT_AUDIT_ON_ALLOW_VERIFY = """
using AgentRuleLint
pkg = AgentRuleLint.AGENTRULELINT_VERSION
ver = string(pkg.major, ".", pkg.minor)
body = "agentrulelint_version = \\"" * ver * "\\"\\n" *
    "[rules.expect-audit]\\nlevel = \\"forbid\\"\\non_allow_rule = \\"warn\\"\\n"
raw = AgentRuleLint.load_toml_string(body, "fixture")
try
    AgentRuleLint.policy_from_dict(raw, "/x/.AgentRuleLint.jl.toml")
    exit(0)
catch err
    err isa AgentRuleLint.ConfigError || rethrow(err)
    exit(42)
end
"""

run_source_mutation(;
    name = "config key table drops on_allow_rule",
    rel_path = "src/config_keys.jl",
    needle = "ConfigKeyEntry(\"on_allow_rule\", ConfigValueKind.ON_ALLOW_RULE, false)",
    replacement = "",
    verify = root -> mutation_verify_script(root, _EXPECT_AUDIT_ON_ALLOW_VERIFY; dir = root),
)
