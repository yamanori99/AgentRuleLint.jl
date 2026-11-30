include("mutation_lib.jl")

run_source_mutation(;
    name = "config rejects builtin rule intent/do_not override",
    rel_path = "src/config.jl",
    needle = "_reject_builtin_rule_doc_override!(id, content)",
    replacement = "",
    verify = root -> begin
        script = joinpath("test", "mutation", "detectors", "config_reject_builtin_rule_doc_override.jl")
        cmd = _julia_project_cmd(root, script)
        return mutation_verify_detected(cmd; dir = root)
    end,
)
