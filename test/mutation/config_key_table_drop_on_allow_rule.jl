include("mutation_lib.jl")

run_source_mutation(;
    name = "config key table drops on_allow_rule",
    rel_path = "src/config_keys.jl",
    needle = "ConfigKeyEntry(\"on_allow_rule\", :on_allow_rule, false)",
    replacement = "",
    verify = root -> begin
        script = join(
            [
                "using Test",
                "using TOML",
                "using AgentRuleLint",
                "ver = string(pkgversion(AgentRuleLint))",
                "body = \"\"\"",
                "agentrulelint_version = \\\"=\\$(ver)\\\"",
                "[rules.expect-audit]",
                "level = \\\"forbid\\\"",
                "on_allow_rule = \\\"warn\\\"",
                "\"\"\"",
                "raw = TOML.parse(body)",
                "err = try",
                "    AgentRuleLint.policy_from_dict(raw, \"/x/.AgentRuleLint.jl.toml\")",
                "    nothing",
                "catch e",
                "    e isa AgentRuleLint.ConfigError ? e.msg : rethrow(e)",
                "end",
                "if err === nothing",
                "    exit($(42))",
                "elseif occursin(\"unknown key\", err) && occursin(\"on_allow_rule\", err)",
                "    exit(0)",
                "else",
                "    error(\"unexpected config error: \", err)",
                "end",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
