include("mutation_lib.jl")

run_source_mutation(;
    name = "config rule missing level falls back to deny",
    rel_path = "src/config.jl",
    needle = "            _config_rule_level_must_be_explicit!(id, \"rules.\$id\")\n            _config_rule_default_level(id)",
    replacement = "            _config_rule_level_must_be_explicit!(id, \"rules.\$id\")\n            Level.DENY",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "config_rule_missing_level_uses_ruledef.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
