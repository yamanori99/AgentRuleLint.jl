include("mutation_lib.jl")

run_source_mutation(;
    name = "config key table drops on_allow_rule",
    rel_path = "src/config_keys.jl",
    needle = "ConfigKeyEntry(\"on_allow_rule\", :on_allow_rule, false)",
    replacement = "",
    verify = root -> begin
        script = join(
            [
                "using AgentRuleLint",
                "names = AgentRuleLint.config_key_names(",
                "    AgentRuleLint.rule_config_key_table(\"expect-audit\"),",
                ")",
                "if \"on_allow_rule\" in names",
                "    exit(0)",
                "else",
                "    exit($(42))",
                "end",
            ],
            '\n',
        )
        return mutation_verify_script(root, script; dir = root)
    end,
)
