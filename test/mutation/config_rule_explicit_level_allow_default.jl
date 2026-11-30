include("mutation_lib.jl")

run_source_mutation(;
    name = "config allow-default rule table may omit level",
    rel_path = "src/config.jl",
    needle = "    _config_rule_level_must_be_explicit!(id, \"rules.\$id\")",
    replacement = "",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "config_rule_explicit_level_allow_default.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
