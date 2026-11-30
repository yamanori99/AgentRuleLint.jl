include("mutation_lib.jl")

run_source_mutation(;
    name = "config omit expect-audit table skips inject",
    rel_path = "src/config.jl",
    needle = "    if get(rules, \"expect-audit\", nothing) === nothing\n        rules[\"expect-audit\"] = rule_def_to_spec(EXPECT_AUDIT_RULE_DEF)\n    end\n",
    replacement = "",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "config_expect_audit_injected_without_table.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
